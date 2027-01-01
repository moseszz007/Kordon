import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/automation/event_emitter.dart';
import '../../../services/project_links.dart';
import '../../../services/settings_storage.dart';
import '../../../services/url_launcher.dart' as ul;
import '../../../vpn/box_vpn_client.dart';
import '../../../services/l10n/locale_controller.dart';
import '../../../widgets/wifi_permission_dialog.dart';

/// §047 Public Intent API — вкладка App Settings → Automation.
///
/// Самодостаточный StatefulWidget: грузит/сохраняет свои настройки сам (через
/// [SettingsStorage]) и синкает в native ([BoxVpnClient]) — не раздувает
/// родительский `_AppSettingsScreenState`.
///
/// Состав:
///   - мастер-toggle «Принимать команды автоматизации» (включает receiver);
///   - список intent-строк команд с кнопкой копирования;
///   - 4 emit-категории (Lifecycle / State / Subscription / Health);
///   - explainer-диалог при первом включении emit-категории;
///   - ссылка на docs.
class AutomationTab extends StatefulWidget {
  const AutomationTab({super.key, required this.padding});

  final EdgeInsets padding;

  @override
  State<AutomationTab> createState() => _AutomationTabState();
}

class _AutomationTabState extends State<AutomationTab> with WidgetsBindingObserver {
  static const _docsUrl =
      ProjectLinks.automationDoc;

  /// (action-строка, подпись с extras) для UI-списка команд.
  static const _commands = <(String, String)>[
    ('com.leadaxe.lxbox.START_VPN', ''),
    ('com.leadaxe.lxbox.STOP_VPN', ''),
    ('com.leadaxe.lxbox.TOGGLE_VPN', ''),
    ('com.leadaxe.lxbox.SWITCH_NODE', 'extra: tag'),
    ('com.leadaxe.lxbox.SET_GROUP', 'extra: group'),
    ('com.leadaxe.lxbox.REBUILD_CONFIG', ''),
    ('com.leadaxe.lxbox.REFRESH_SUBS', 'extra: force'),
    ('com.leadaxe.lxbox.RESET_NETWORK', ''),
    ('com.leadaxe.lxbox.URLTEST_GROUP', 'extra: group'),
    ('com.leadaxe.lxbox.URLTEST_ALL', ''),
  ];

  bool _loaded = false;
  bool _wifiAutoEnabled = false;
  bool _batteryOk = true;
  List<String> _homeWifiSsids = <String>[];
  bool _receiveEnabled = false;
  bool _emitLifecycle = false;
  bool _emitState = false;
  bool _emitSubs = false;
  // §721 — Android AppFunctions: строка видна только на Android 16+ (API 36).
  bool _appFunctionsSupported = false;
  bool _appFunctionsEnabled = false;
  // §750 — шлюз ассистента: группа «Изменения» (по умолчанию выкл.).
  bool _appFunctionsAllowChanges = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _loaded && _wifiAutoEnabled) {
      _refreshBattery();
    }
  }

  Future<void> _refreshBattery() async {
    var ok = true;
    try {
      ok = await BoxVpnClient.I.isIgnoringBatteryOptimizations();
    } catch (_) {}
    if (mounted) setState(() => _batteryOk = ok);
  }

  Future<void> _load() async {
    final wifiAuto = await SettingsStorage.getWifiAutomation();
    var batteryOk = true;
    try {
      batteryOk = await BoxVpnClient.I.isIgnoringBatteryOptimizations();
    } catch (_) {}
    final receive = await SettingsStorage.getAutomationReceiveEnabled();
    final lifecycle = await SettingsStorage.getAutomationEmitLifecycle();
    final state = await SettingsStorage.getAutomationEmitState();
    final subs = await SettingsStorage.getAutomationEmitSubs();
    final appFunctions = await SettingsStorage.getAppFunctionsEnabled();
    final allowChanges = await SettingsStorage.getAppFunctionsAllowChanges();
    final appFunctionsSupported = await _isAndroid16OrNewer();
    if (!mounted) return;
    setState(() {
      _wifiAutoEnabled = wifiAuto.enabled;
      _batteryOk = batteryOk;
      _homeWifiSsids = List<String>.from(wifiAuto.ssids);
      _receiveEnabled = receive;
      _emitLifecycle = lifecycle;
      _emitState = state;
      _emitSubs = subs;
      _appFunctionsEnabled = appFunctions;
      _appFunctionsAllowChanges = allowChanges;
      _appFunctionsSupported = appFunctionsSupported;
      _loaded = true;
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _persistWifiAutomation() =>
      SettingsStorage.saveWifiAutomation(
        enabled: _wifiAutoEnabled,
        ssids: _homeWifiSsids,
      );

  Future<void> _onWifiAutomationChanged(bool value) async {
    if (value) {
      final r = await ul.UrlLauncher.getCurrentWifiInfo();
      if (!mounted) return;
      if (r is ul.WifiInfoError && r.missing.isNotEmpty) {
        await WifiPermissionDialog.show(context, missing: r.missing);
        if (!mounted) return;
        final again = await ul.UrlLauncher.getCurrentWifiInfo();
        if (!mounted) return;
        if (again is ul.WifiInfoError && again.missing.isNotEmpty) {
          _toast(getLocalText.s("Wi-Fi name permission is required"));
          return;
        }
      }
    }
    setState(() => _wifiAutoEnabled = value);
    await _persistWifiAutomation();
    if (value) {
      await _refreshBattery();
      _toast(getLocalText.s("Auto VPN by Wi-Fi is on"));
    }
  }

  Future<void> _openBatterySettings() async {
    try {
      await BoxVpnClient.I.openBatteryOptimizationSettings();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _refreshBattery();
  }

  Future<void> _openAppSettings() async {
    try {
      await BoxVpnClient.I.openAppDetailsSettings();
    } catch (_) {}
  }

  Future<void> _addWifiSsid(String raw) async {
    final ssid = SettingsStorage.normalizeWifiSsid(raw);
    if (ssid.isEmpty) return;
    if (_homeWifiSsids.contains(ssid)) {
      _toast(getLocalText.s("Already added"));
      return;
    }
    setState(() => _homeWifiSsids = [..._homeWifiSsids, ssid]);
    await _persistWifiAutomation();
  }

  Future<void> _removeWifiSsid(String ssid) async {
    setState(() => _homeWifiSsids =
        _homeWifiSsids.where((s) => s != ssid).toList(growable: false));
    await _persistWifiAutomation();
  }

  Future<void> _addCurrentWifi() async {
    final r = await ul.UrlLauncher.getCurrentWifiInfo();
    if (!mounted) return;
    switch (r) {
      case ul.WifiInfoSuccess(:final ssid):
        await _addWifiSsid(ssid);
        break;
      case ul.WifiInfoError(:final reason, :final missing):
        if (missing.isNotEmpty) {
          await WifiPermissionDialog.show(context, missing: missing);
          return;
        }
        final msg = switch (reason) {
          'no_wifi' => getLocalText.s("Connect to Wi-Fi first"),
          'location_disabled' =>
            getLocalText.s("Turn on location to read the Wi-Fi name"),
          _ => getLocalText.s("Could not read the current Wi-Fi"),
        };
        _toast(msg);
        break;
    }
  }

  Future<void> _addManualWifi() async {
    final ctrl = TextEditingController();
    final ssid = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(getLocalText.s("Add Wi-Fi name")),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: getLocalText.s("Wi-Fi name"),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(getLocalText.s("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: Text(getLocalText.s("Add")),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (ssid != null) await _addWifiSsid(ssid);
  }

  static Future<bool> _isAndroid16OrNewer() async {
    try {
      if (!Platform.isAndroid) return false;
      return (await DeviceInfoPlugin().androidInfo).version.sdkInt >= 36;
    } catch (_) {
      return false;
    }
  }

  Future<void> _onAppFunctionsChanged(bool value) async {
    setState(() => _appFunctionsEnabled = value);
    await SettingsStorage.setAppFunctionsEnabled(value);
    await BoxVpnClient.I.setAppFunctionsEnabled(value);
  }

  /// §750 — тумблер читает сам шлюз (Dart); зеркало в натив не нужно.
  Future<void> _onAllowChangesChanged(bool value) async {
    setState(() => _appFunctionsAllowChanges = value);
    await SettingsStorage.setAppFunctionsAllowChanges(value);
  }

  // ─── Master toggle ──────────────────────────────────────────────────────────

  Future<void> _onReceiveChanged(bool value) async {
    if (value) {
      final ok = await _confirmEnableReceiver();
      if (ok != true) return;
    }
    setState(() => _receiveEnabled = value);
    await SettingsStorage.setAutomationReceiveEnabled(value);
    await BoxVpnClient.I.setAutomationEnabled(value);
  }

  Future<bool?> _confirmEnableReceiver() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(getLocalText.s("Enable command receiver?")),
        content: Text(getLocalText.s("Any app on this device will be able to control the VPN via broadcast commands while this is on. Only turn it on if you use Tasker / Macrodroid and understand the implications.")),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(getLocalText.s("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(getLocalText.s("Enable")),
          ),
        ],
      ),
    );
  }

  // ─── Emit categories ─────────────────────────────────────────────────────────

  Future<void> _onEmitChanged(
    bool value,
    Future<void> Function(bool) persist,
    void Function(bool) apply,
  ) async {
    if (value && !await SettingsStorage.getAutomationExplainerShown()) {
      final ok = await _showEmitExplainer();
      if (ok != true) return;
      await SettingsStorage.setAutomationExplainerShown(true);
    }
    setState(() => apply(value));
    await persist(value);
    await AutomationEventEmitter.I.reload();
  }

  Future<bool?> _showEmitExplainer() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(getLocalText.s("Emitting events outward")),
        content: Text(getLocalText.s("Enabling this category lets other apps receive Kordon events.\n\nEvents do NOT contain subscription / config secrets — only labels (node tags, group names, status).")),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(getLocalText.s("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(getLocalText.s("Continue")),
          ),
        ],
      ),
    );
  }

  // ─── Clipboard ───────────────────────────────────────────────────────────────

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(getLocalText.s("%s copied", label)),
          duration: const Duration(seconds: 1)),
    );
  }

  // ─── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return ListView(
      padding: widget.padding,
      children: [
        // ── Auto VPN by Wi-Fi ───────────────────────────────────────────
        Text(getLocalText.s("Auto VPN by Wi-Fi"),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          getLocalText.s(
              "When connected to a home Wi-Fi, Kordon turns off. On any other Wi-Fi or mobile data, Kordon turns on automatically."),
          style: muted,
        ),
        SwitchListTile(
          title: Text(getLocalText.s("Auto-switch by Wi-Fi")),
          subtitle: Text(getLocalText.s(
              "Keeps a small notification while on and follows the connected network")),
          secondary: const Icon(Icons.wifi_tethering),
          value: _wifiAutoEnabled,
          onChanged:
              _loaded ? (bool v) => _onWifiAutomationChanged(v) : null,
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 4, bottom: 2),
          child: Text(getLocalText.s("Home Wi-Fi networks"),
              style: theme.textTheme.titleSmall),
        ),
        if (_homeWifiSsids.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(getLocalText.s("No home Wi-Fi networks yet"),
                style: muted),
          )
        else
          for (final ssid in _homeWifiSsids)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.wifi, size: 20),
              title: Text(ssid),
              trailing: IconButton(
                tooltip: getLocalText.s("Remove"),
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () => _removeWifiSsid(ssid),
              ),
            ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              onPressed: _loaded ? _addCurrentWifi : null,
              icon: const Icon(Icons.wifi_find, size: 18),
              label: Text(getLocalText.s("Add current Wi-Fi")),
            ),
            TextButton.icon(
              onPressed: _loaded ? _addManualWifi : null,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(getLocalText.s("Add manually")),
            ),
          ],
        ),
        if (_wifiAutoEnabled && !_batteryOk)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  getLocalText.s(
                      "Background restrictions may stop Wi-Fi automation"),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  getLocalText.s(
                      "Allow Kordon to run without battery optimization and enable autostart in system settings so the automation keeps working in the background."),
                  style: muted,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _openBatterySettings,
                      icon: const Icon(Icons.battery_alert_outlined, size: 18),
                      label: Text(
                          getLocalText.s("Disable battery optimization")),
                    ),
                    TextButton(
                      onPressed: _openAppSettings,
                      child: Text(getLocalText.s("App settings")),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const Divider(height: 28),

        Text(getLocalText.s("Automation API"),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          getLocalText.s("Control Kordon from Tasker / Macrodroid / Llama and other automation apps via Android broadcast intents."),
          style: muted,
        ),
        const Divider(height: 28),

        // ─── Master ───
        Text(getLocalText.s("Command receiver"),
            style: theme.textTheme.titleSmall),
        SwitchListTile(
          title: Text(getLocalText.s("Accept automation commands")),
          subtitle: Text(getLocalText.s("Start / Stop / Toggle / Switch / Refresh / … (default OFF)")),
          secondary: const Icon(Icons.settings_remote),
          value: _receiveEnabled,
          onChanged: _loaded ? _onReceiveChanged : null,
        ),

        // ─── AI assistants (Android AppFunctions, 16+) ───
        if (_appFunctionsSupported) ...[
          const Divider(height: 28),
          Text(
            getLocalText.s("AI assistants"),
            style: theme.textTheme.titleSmall,
          ),
          SwitchListTile(
            title: Text(getLocalText.s("AI assistant control")),
            subtitle: Text(
              getLocalText.s(
                "Let Android assistants control the VPN, run network checks and read your routing setup (Android 16+)",
              ),
            ),
            secondary: const Icon(Icons.assistant),
            value: _appFunctionsEnabled,
            onChanged: _loaded ? _onAppFunctionsChanged : null,
          ),
          // §750 — активен только при включённом первом; выключение первого
          // второй не сбрасывает.
          SwitchListTile(
            title: Text(getLocalText.s("Let assistants change settings")),
            subtitle: Text(
              getLocalText.s(
                "Assistants can add and edit routing rules and Directions and turn sources on or off without asking",
              ),
            ),
            secondary: const Icon(Icons.edit_note),
            value: _appFunctionsAllowChanges,
            onChanged: _loaded && _appFunctionsEnabled
                ? _onAllowChangesChanged
                : null,
          ),
        ],

        const Divider(height: 28),

        // ─── Commands ───
        Text(getLocalText.s("Commands (intent actions)"),
            style: theme.textTheme.titleSmall),
        const SizedBox(height: 2),
        Text(
          getLocalText.s("Paste into the \"Send Intent\" of your automation app. Target: Broadcast Receiver."),
          style: muted,
        ),
        const SizedBox(height: 4),
        for (final (action, extra) in _commands)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(
              action,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            subtitle: extra.isEmpty ? null : Text(extra, style: muted),
            trailing: IconButton(
              tooltip: getLocalText.s("Copy"),
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () =>
                  _copy(action, getLocalText.s("Command")),
            ),
          ),

        const Divider(height: 28),

        // ─── Emit categories ───
        Text(getLocalText.s("Outbound events (emit)"),
            style: theme.textTheme.titleSmall),
        // Хинт про request-response: успех команды приходит в State
        // (ACTIVE_NODE_CHANGED), а провал — как VPN_ERROR в Lifecycle. Юзеры
        // легко включают только одну категорию и не получают вторую половину.
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Text(
            getLocalText.s(
              "For command confirmations, enable both Lifecycle and State: "
              "success arrives in State, failures as VPN_ERROR in Lifecycle.",
            ),
            style: muted,
          ),
        ),
        SwitchListTile(
          title: Text(getLocalText.s("Lifecycle")),
          subtitle: const Text(
            // l10n-exempt: broadcast event names (wire values)
            'VPN_CONNECTED · VPN_DISCONNECTED · VPN_ERROR · VPN_REVOKED · '
            'UPDATE_AVAILABLE · PERMISSION_NEEDED',
          ),
          value: _emitLifecycle,
          onChanged: _loaded
              ? (v) => _onEmitChanged(v,
                  SettingsStorage.setAutomationEmitLifecycle,
                  (x) => _emitLifecycle = x)
              : null,
        ),
        SwitchListTile(
          title: Text(getLocalText.s("State")),
          subtitle: const Text(
              // l10n-exempt: broadcast event names (wire values)
              'ACTIVE_NODE_CHANGED · ACTIVE_GROUP_CHANGED · NODE_ALREADY_ACTIVE'),
          value: _emitState,
          onChanged: _loaded
              ? (v) => _onEmitChanged(v,
                  SettingsStorage.setAutomationEmitState, (x) => _emitState = x)
              : null,
        ),
        SwitchListTile(
          title: Text(getLocalText.s("Subscription")),
          // l10n-exempt: broadcast event names (wire values)
          subtitle: const Text('SUB_REFRESHED · SUB_REFRESH_FAILED'),
          value: _emitSubs,
          onChanged: _loaded
              ? (v) => _onEmitChanged(v,
                  SettingsStorage.setAutomationEmitSubs, (x) => _emitSubs = x)
              : null,
        ),
        // §605 — категории Health в UI нет: источника событий нет (042F
        // won't-fix), тумблер ничего не включал. Имена зарезервированы.

        const Divider(height: 28),
        OutlinedButton.icon(
          onPressed: () => ul.UrlLauncher.open(_docsUrl),
          icon: const Icon(Icons.menu_book_outlined, size: 18),
          label: Text(getLocalText.s("Documentation and Tasker recipes")),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
