import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controllers/home_controller.dart';
import '../controllers/subscription_controller.dart';
import '../models/direction.dart';
import '../models/server_list.dart';
import '../services/direction_mutations.dart';
import '../services/l10n/locale_controller.dart';
import '../services/pending_group_picks.dart';
import '../services/settings_storage.dart';
import '../services/subscription/auto_updater.dart';
import '../services/warpscout_service.dart';
import '../widgets/safe_bottom.dart';
import 'chain_edit/chain_edit_flow.dart';

/// Curated list of Russian domains for the MASQUE H2 SNI checker. Kept short:
/// popular domains that are usually present in operator whitelists.
const List<String> _sniDomains = [
  'gosuslugi.ru',
  'www.sberbank.ru',
  'www.ozon.ru',
  'www.wildberries.ru',
  'www.avito.ru',
  'ya.ru',
  'vk.com',
  'mail.ru',
  'www.rzd.ru',
  'lkfl2.nalog.ru',
  'www.mos.ru',
  'www.mts.ru',
  'www.beeline.ru',
  'www.megafon.ru',
  'www.rt.ru',
  'dzen.ru',
];

const _formKey = 'warpscout.form.v1';
const _resultKey = 'warpscout.result.v1';

/// Embedded WarpScout scanner: runs the bundled vernette/warpscout CLI and
/// exposes endpoint details, MASQUE/SNI checks, config export and direct add
/// to Kordon servers.
class WarpScoutScreen extends StatefulWidget {
  const WarpScoutScreen({
    super.key,
    required this.subController,
    required this.homeController,
    required this.autoUpdater,
  });

  final SubscriptionController subController;
  final HomeController homeController;
  final AutoUpdater autoUpdater;

  @override
  State<WarpScoutScreen> createState() => _WarpScoutScreenState();
}

class _WarpScoutScreenState extends State<WarpScoutScreen> {
  final _vpn = WarpScoutService();
  final Set<String> _selectedSnis = Set<String>.from(_sniDomains);
  final Set<String> _customSnis = <String>{};
  final _customSni = TextEditingController();
  final _port = TextEditingController();
  final _timeout = TextEditingController(text: '2');
  final _jobs = TextEditingController(text: '10');
  final _tunnelPings = TextEditingController(text: '10');
  final _pingTarget = TextEditingController();
  final _customTarget = TextEditingController();
  final _includeNodes = TextEditingController();
  final _excludeNodes = TextEditingController();
  final _includeCountries = TextEditingController();
  final _excludeCountries = TextEditingController();
  final _mtu = TextEditingController();
  final _dns = TextEditingController();
  final _through = TextEditingController();
  final _awgJc = TextEditingController();
  final _awgJmin = TextEditingController();
  final _awgJmax = TextEditingController();
  final _awgI1 = TextEditingController();
  final _masqueSni = TextEditingController();
  final _masqueAttempts = TextEditingController(text: '3');

  Timer? _timer;
  Map<String, dynamic> _status = const {};
  bool _starting = false;
  bool _sniMode = false;
  bool _autoAddSni = false;
  bool _addingAllSnis = false;
  String _autoAddedSig = '';
  String? _adding;
  String _preset = 'standard';
  String _protocol = 'awg31';
  bool _ipv6 = false;
  bool _speedTest = false;
  bool _awgAutoI1 = false;
  String _innerProto = 'wg';
  String _sweepPorts = '';
  String _bestBy = 'ping';
  String _awgGenI1 = 'quic';

  List<TextEditingController> get _controllers => [
        _port,
        _timeout,
        _jobs,
        _tunnelPings,
        _pingTarget,
        _customTarget,
        _includeNodes,
        _excludeNodes,
        _includeCountries,
        _excludeCountries,
        _mtu,
        _dns,
        _through,
        _awgJc,
        _awgJmin,
        _awgJmax,
        _awgI1,
        _masqueSni,
        _masqueAttempts,
        _customSni,
      ];

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await _loadSaved();
    if (!mounted) return;
    await _refresh();
    _timer = Timer.periodic(
        const Duration(seconds: 1), (_) => unawaited(_refresh()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final formRaw = prefs.getString(_formKey);
      if (formRaw != null && formRaw.isNotEmpty) {
        final m = jsonDecode(formRaw) as Map<String, dynamic>;
        _preset = (m['preset'] ?? _preset).toString();
        final p = (m['protocol'] ?? _protocol).toString();
        _protocol = _protocols.any((e) => e.$1 == p) ? p : _protocol;
        _ipv6 = m['ipv6'] == true;
        _speedTest = m['speedTest'] == true;
        _awgAutoI1 = m['awgAutoI1'] == true;
        final ip = (m['innerProtocol'] ?? _innerProto).toString();
        _innerProto = _innerProtos.contains(ip) ? ip : 'wg';
        final sw = (m['sweepPorts'] ?? '').toString();
        _sweepPorts = sw == 'open' || sw == 'all' ? sw : '';
        final bb = (m['bestBy'] ?? 'ping').toString();
        _bestBy = bb == 'speed' ? 'speed' : 'ping';
        final gi = (m['awgGenI1'] ?? 'quic').toString();
        _awgGenI1 = _i1Protos.contains(gi) ? gi : 'quic';
        _port.text = (m['port'] ?? '').toString();
        _timeout.text = (m['timeoutSec'] ?? '2').toString();
        _jobs.text = (m['jobs'] ?? '10').toString();
        _tunnelPings.text = (m['tunnelPingCount'] ?? '10').toString();
        _pingTarget.text = (m['pingTarget'] ?? '').toString();
        _customTarget.text = (m['customTarget'] ?? '').toString();
        _includeNodes.text = (m['includeNodes'] ?? '').toString();
        _excludeNodes.text = (m['excludeNodes'] ?? '').toString();
        _includeCountries.text = (m['includeCountries'] ?? '').toString();
        _excludeCountries.text = (m['excludeCountries'] ?? '').toString();
        _mtu.text = (m['mtu'] ?? '').toString();
        _dns.text = (m['dns'] ?? '').toString();
        _through.text = (m['throughEndpoint'] ?? '').toString();
        _awgJc.text = (m['awgJunkCount'] ?? '').toString();
        _awgJmin.text = (m['awgJunkMin'] ?? '').toString();
        _awgJmax.text = (m['awgJunkMax'] ?? '').toString();
        _awgI1.text = (m['awgI1'] ?? '').toString();
        _masqueSni.text = (m['masqueSni'] ?? '').toString();
        _masqueAttempts.text = (m['masqueAttempts'] ?? '3').toString();
        _sniMode = m['sniMode'] == true;
        _autoAddSni = m['autoAddSni'] == true;
        final customs = m['customSnis'];
        if (customs is List) {
          for (final e in customs) {
            final d = _normalizeSniDomain(e.toString());
            if (_isValidSniDomain(d) && !_sniDomains.contains(d)) {
              _customSnis.add(d);
            }
          }
        }
        final snis = m['snis'];
        if (snis is List && snis.isNotEmpty) {
          final known = _allSniDomains.toSet();
          _selectedSnis
            ..clear()
            ..addAll(snis
                .map((e) => _normalizeSniDomain(e.toString()))
                .where(known.contains));
        }
      }
      final savedResult = prefs.getString(_resultKey);
      if (savedResult != null && savedResult.isNotEmpty) {
        final r = jsonDecode(savedResult) as Map<String, dynamic>;
        if (mounted) setState(() => _status = r);
      }
    } catch (_) {
      // Saved state is best effort.
    }
  }

  Future<void> _saveForm() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final m = _formMap();
      m['preset'] = _preset;
      m['sniMode'] = _sniMode;
      m['autoAddSni'] = _autoAddSni;
      m['customSnis'] = _customSnis.toList();
      m['snis'] = _selectedSnis.toList();
      await prefs.setString(_formKey, jsonEncode(m));
    } catch (_) {}
  }

  Future<void> _saveResult(Map<String, dynamic> status) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_resultKey, jsonEncode(status));
    } catch (_) {}
  }

  Map<String, dynamic> _formMap({String? protocol, String? masqueSni}) {
    final proto = protocol ?? _protocol;
    var pings = int.tryParse(_tunnelPings.text.trim()) ?? 0;
    if (_pingTarget.text.trim().isNotEmpty && pings <= 0) pings = 10;
    return {
      'protocol': proto,
      'ipv6': _ipv6,
      'port': int.tryParse(_port.text.trim()) ?? 0,
      'timeoutSec': int.tryParse(_timeout.text.trim()) ?? 2,
      'jobs': int.tryParse(_jobs.text.trim()) ?? 10,
      'samplePerSubnet': _preset == 'full' ? 0 : 5,
      'full': _preset == 'full',
      'customTarget': _customTarget.text.trim(),
      'tunnelPingCount': pings,
      'pingTarget': _pingTarget.text.trim(),
      'speedTest': _speedTest || _bestBy == 'speed',
      'bestBy': _bestBy,
      'sweepPorts': _sweepPorts,
      'throughEndpoint': _through.text.trim(),
      'innerProtocol': _innerProto,
      'includeNodes': _includeNodes.text.trim(),
      'excludeNodes': _excludeNodes.text.trim(),
      'includeCountries': _includeCountries.text.trim(),
      'excludeCountries': _excludeCountries.text.trim(),
      'awgJunkCount': int.tryParse(_awgJc.text.trim()) ?? 0,
      'awgJunkMin': int.tryParse(_awgJmin.text.trim()) ?? 0,
      'awgJunkMax': int.tryParse(_awgJmax.text.trim()) ?? 0,
      'awgI1': _awgI1.text.trim(),
      'awgAutoI1': _awgAutoI1,
      'awgGenI1': _awgGenI1,
      'masqueSni': masqueSni ?? _masqueSni.text.trim(),
      'masqueAttempts': int.tryParse(_masqueAttempts.text.trim()) ?? 3,
      'mtu': int.tryParse(_mtu.text.trim()) ?? 0,
      'dns': _dns.text.trim(),
    };
  }

  String _optionsJson({String? protocol, String? masqueSni}) =>
      jsonEncode(_formMap(protocol: protocol, masqueSni: masqueSni));

  List<String> get _allSniDomains => [
        ..._sniDomains,
        ..._customSnis.where((d) => !_sniDomains.contains(d)),
      ];

  String _normalizeSniDomain(String raw) {
    var d = raw.trim().toLowerCase();
    final scheme = d.indexOf('://');
    if (scheme >= 0) d = d.substring(scheme + 3);
    final slash = d.indexOf('/');
    if (slash >= 0) d = d.substring(0, slash);
    final colon = d.indexOf(':');
    if (colon >= 0) d = d.substring(0, colon);
    d = d.replaceAll(RegExp(r'\s+'), '');
    while (d.endsWith('.')) {
      d = d.substring(0, d.length - 1);
    }
    return d;
  }

  bool _isValidSniDomain(String d) =>
      d.isNotEmpty &&
      d.length <= 253 &&
      d.contains('.') &&
      !d.startsWith('.') &&
      !d.contains('..') &&
      RegExp(r'^[a-z0-9.-]+$').hasMatch(d);

  void _addCustomSni() {
    if (_running) return;
    final d = _normalizeSniDomain(_customSni.text);
    if (!_isValidSniDomain(d)) {
      _toast(getLocalText.s("Enter a domain"));
      return;
    }
    setState(() {
      if (!_sniDomains.contains(d)) _customSnis.add(d);
      _selectedSnis.add(d);
      _customSni.clear();
    });
    unawaited(_saveForm());
  }

  void _removeCustomSni(String d) {
    if (_running) return;
    setState(() {
      _customSnis.remove(d);
      _selectedSnis.remove(d);
    });
    unawaited(_saveForm());
  }

  /// Direction of the Home dropdown where the auto-select WarpScout group
  /// should be picked (current one, or the saved one when the tunnel is down).
  Future<String> _targetDirection() async {
    final sel = widget.homeController.state.selectedGroup;
    if (sel != null && sel.isNotEmpty) return sel;
    final saved = await SettingsStorage.getHomeDirection();
    return saved.isEmpty ? 'vpn-1' : saved;
  }

  Future<void> _refresh() async {
    try {
      final raw = await _vpn.status();
      if (raw == null || raw.isEmpty || !mounted) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final active = m['state'] != 'idle' || m['has_result'] == true;
      final keepSaved = !active && _status['has_result'] == true;
      if (keepSaved) return;
      setState(() => _status = m);
      if (m['has_result'] == true && m['state'] == 'done') {
        unawaited(_saveResult(m));
        if (_sniMode && _autoAddSni) unawaited(_maybeAutoAddSni(m));
      }
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_starting) return;
    final state = (_status['state'] ?? 'idle').toString();
    if (state == 'scanning' || state == 'starting' || state == 'registering') {
      return;
    }
    if (_sniMode && _selectedSnis.isEmpty) {
      _toast(getLocalText.s("Select at least one SNI"));
      return;
    }
    setState(() {
      _starting = true;
      if (_sniMode) _autoAddedSig = '';
    });
    await _saveForm();
    try {
      final raw = _sniMode
          ? await _vpn.startSni(_selectedSnis.join(','),
              options: _optionsJson(protocol: 'masque-h2'))
          : await _vpn.start(options: _optionsJson());
      if (raw != null && raw.isNotEmpty && mounted) {
        setState(() => _status = jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _stop() async {
    try {
      await _vpn.stop();
    } catch (_) {}
    await _refresh();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  /// SNI scan results that reached Cloudflare WARP (the best working node's
  /// endpoint is in `best_ip` / `best_port`).
  List<Map<String, dynamic>> _workingSniResults(Map<String, dynamic> status) {
    final raw = (status['sni_results'] as List?) ?? const [];
    final out = <Map<String, dynamic>>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final m = e.cast<String, dynamic>();
      if (m['ok'] != true) continue;
      if (((m['working'] as num?)?.toInt() ?? 0) <= 0) continue;
      final sni = (m['sni'] ?? '').toString().trim();
      final ip = (m['best_ip'] ?? '').toString().trim();
      final port = (m['best_port'] ?? '').toString().trim();
      if (sni.isEmpty || ip.isEmpty || port.isEmpty) continue;
      out.add(m);
    }
    return out;
  }

  String _sniSig(List<Map<String, dynamic>> working) => [
        for (final m in working)
          '${m['sni']}|${m['best_ip']}:${m['best_port']}|${m['working']}',
      ].join(',');

  Future<void> _maybeAutoAddSni(Map<String, dynamic> status) async {
    if (!_autoAddSni || _addingAllSnis || _adding != null || _running) return;
    final working = _workingSniResults(status);
    if (working.isEmpty) return;
    final sig = _sniSig(working);
    if (sig == _autoAddedSig) return;
    _autoAddedSig = sig;
    await _addWorkingSnis(working);
  }

  Future<void> _addAllWorkingSnis() async {
    if (_addingAllSnis || _adding != null) return;
    final working = _workingSniResults(_status);
    if (working.isEmpty) {
      _toast(getLocalText.s("No working SNI to add"));
      return;
    }
    await _addWorkingSnis(working);
  }

  Future<void> _addWorkingSnis(List<Map<String, dynamic>> working) async {
    if (_addingAllSnis) return;
    setState(() => _addingAllSnis = true);
    try {
      final nodes = <({String baseTag, String Function(String tag) uriFor})>[];
      final seen = <String>{};
      for (final m in working) {
        final sni = (m['sni'] ?? '').toString().trim();
        final ip = (m['best_ip'] ?? '').toString().trim();
        final port = (m['best_port'] ?? '').toString().trim();
        if (sni.isEmpty || ip.isEmpty || port.isEmpty) continue;
        if (!seen.add('$ip:$port|$sni')) continue;
        final raw = await _vpn.config(ip, port,
            options: _optionsJson(protocol: 'masque-h2', masqueSni: sni));
        final res = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
        if (res == null || res['ok'] != true) continue;
        final cfg = (res['config'] ?? '').toString().trim();
        if (cfg.isEmpty) continue;
        nodes.add((
          baseTag: 'Kordon $sni',
          uriFor: (tag) {
            try {
              final obj = jsonDecode(cfg) as Map<String, dynamic>;
              obj['tag'] = tag;
              return jsonEncode(obj);
            } catch (_) {
              return cfg;
            }
          },
        ));
      }
      if (nodes.isEmpty) {
        if (mounted) _toast(getLocalText.s("WarpScout config failed"));
        return;
      }
      // Plain servers (not a folder group): they take part in the Direction's
      // auto-select twin <direction>-auto — the "Auto" option on Home that
      // picks the working server by itself.
      final r = await widget.subController.addWarpQuickStartServers(nodes);
      final addErr = widget.subController.lastError;
      if (addErr != null) {
        if (mounted) _toast(addErr.render());
        return;
      }
      final direction = await _targetDirection();
      final autoTag = '$direction-auto';
      // Turn the Direction's "Auto" option on when it was off, so it exists.
      try {
        final dirs = await SettingsStorage.getDirections();
        final i = dirs.indexWhere((d) => d.tag == direction);
        if (i >= 0 && dirs[i].auto == null) {
          await DirectionMutations.update(
            dirs[i].copyWith(auto: const DirectionAuto(mode: kNewAutoMode)),
            widget.subController,
          );
        }
      } catch (_) {}
      await regenerateSourcesConfig(widget.subController, widget.homeController);
      // Pick "Auto" in the Direction: with the tunnel down the pick is applied
      // when the core starts, with the tunnel up switch live (retry while the
      // core reloads the config).
      await PendingGroupPicks.picked(direction, autoTag);
      if (widget.homeController.state.tunnelUp) {
        for (var i = 0; i < 4; i++) {
          if (await widget.homeController.switchNode(autoTag)) break;
          if (!widget.homeController.state.tunnelUp) break;
          await Future<void>.delayed(const Duration(milliseconds: 600));
        }
      }
      if (!mounted) return;
      _toast(getLocalText.s("Added to servers: %d", r.tags.length));
    } catch (e) {
      if (mounted) _toast(e.toString());
    } finally {
      if (mounted) setState(() => _addingAllSnis = false);
    }
  }

  Future<void> _addEndpoint(String ip, String port, String label,
      {String? protocol, String? masqueSni}) async {
    if (ip.isEmpty || port.isEmpty || _adding != null) return;
    setState(() => _adding = label);
    try {
      final raw = await _vpn.config(ip, port,
          options: _optionsJson(protocol: protocol, masqueSni: masqueSni));
      final res = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      if (res == null || res['ok'] != true) {
        final fallbackErr = getLocalText.s("WarpScout config failed");
        final err = res == null ? fallbackErr : (res['error'] ?? fallbackErr).toString();
        _toast(err);
        return;
      }
      final cfg = (res['config'] ?? '').toString().trim();
      if (cfg.isEmpty) {
        _toast(getLocalText.s("WarpScout config failed"));
        return;
      }
      await widget.subController.addFromInput(cfg, origin: UserSource.paste);
      final addErr = widget.subController.lastError;
      if (addErr != null) {
        _toast(addErr.render());
        return;
      }
      await regenerateSourcesConfig(widget.subController, widget.homeController);
      if (!mounted) return;
      _toast(getLocalText.s("Added to servers"));
    } catch (e) {
      if (mounted) _toast(e.toString());
    } finally {
      if (mounted) setState(() => _adding = null);
    }
  }

  Future<void> _copyConfig(String ip, String port,
      {String? protocol, String? masqueSni}) async {
    if (ip.isEmpty || port.isEmpty) return;
    try {
      final raw = await _vpn.config(ip, port,
          options: _optionsJson(protocol: protocol, masqueSni: masqueSni));
      final res = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
      final cfg = (res?['config'] ?? '').toString().trim();
      if (res == null || res['ok'] != true || cfg.isEmpty) {
        final fallbackErr = getLocalText.s("WarpScout config failed");
        final err = res == null ? fallbackErr : (res['error'] ?? fallbackErr).toString();
        _toast(err);
        return;
      }
      await Clipboard.setData(ClipboardData(text: cfg));
      _toast(getLocalText.s("Config copied"));
    } catch (e) {
      _toast(e.toString());
    }
  }

  String _stateLabel(String s) => switch (s) {
        'registering' => getLocalText.s("Registering WARP account..."),
        'scanning' => _sniMode
            ? getLocalText.s("Checking MASQUE H2 SNI...")
            : getLocalText.s("Scanning WARP endpoints..."),
        'done' => getLocalText.s("Scan complete"),
        'error' => getLocalText.s("Scan error"),
        _ => getLocalText.s("Ready to scan"),
      };

  String _protocolLabel(String id) => switch (id) {
        'wg' => getLocalText.s("WG"),
        'awg' => getLocalText.s("AWG"),
        'awg31' => getLocalText.s("AWG 3.1"),
        'masque' => getLocalText.s("MASQUE H3"),
        'masque-h2' => getLocalText.s("MASQUE H2"),
        _ => id,
      };

  String _presetLabel(String id) => switch (id) {
        'durable' => getLocalText.s("Durable"),
        'full' => getLocalText.s("Full"),
        _ => getLocalText.s("Standard"),
      };

  String _phaseLabel(String p) => switch (p) {
        'ports' => getLocalText.s("Ports"),
        'tunnels' => getLocalText.s("Tunnels"),
        'speed' => getLocalText.s("Speed test"),
        _ => p,
      };

  String _numText(Object? v, String unit) {
    if (v == null) return '';
    if (v is num) {
      final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
      return '$s $unit';
    }
    return '${v.toString()} $unit';
  }

  String _joinParts(Iterable<Object?> parts) =>
      parts.map((e) => e?.toString().trim() ?? '').where((e) => e.isNotEmpty).join(' · ');

  Widget _sectionTitle(String label) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(label,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary)),
      );

  Widget _field(String label, TextEditingController controller,
      {bool numeric = false, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(signed: false)
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _choiceWrap(
      List<(String, String)> options, String selected, ValueChanged<String> onPick) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final (id, label) in options)
          ChoiceChip(
            label: Text(label),
            selected: selected == id,
            onSelected: (v) {
              if (v) {
                setState(() => onPick(id));
              }
            },
          ),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    final shown = value.trim().isEmpty ? '—' : value;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Expanded(
            flex: 5,
            child: Text(shown,
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }

  Widget _endpointCard(Map<String, dynamic> raw) {
    final endpoint = (raw['endpoint'] ?? '').toString();
    final ip = (raw['ip'] ?? '').toString();
    final port = (raw['port'] ?? '').toString();
    final node = _joinParts([
      raw['node'],
      raw['node_country'],
      raw['node_city'],
    ]);
    final seen = (raw['seen_as'] ?? '').toString();
    final ping = _numText(raw['ping_ms'], 'ms');
    final tunPing = _numText(raw['tun_ping_ms'], 'ms');
    final loss = _numText(raw['loss_pct'], '%');
    final speed = _numText(raw['speed_mbps'], 'Mbps');
    final isBest = endpoint.isNotEmpty && endpoint == (_status['best'] ?? '').toString();
    final torn = raw['torn'] == true;
    final bestLabel = getLocalText.s("Best");
    final tornLabel = getLocalText.s("Torn down");
    final showEndpoint = ip.isEmpty ? endpoint : ip;
    final title = endpoint.isNotEmpty ? endpoint : '$ip:$port';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title,
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600)),
                ),
                if (isBest)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(bestLabel),
                  ),
                if (torn)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(tornLabel),
                    ),
                  ),
              ],
            ),
            const Divider(height: 12),
            _infoRow(getLocalText.s("Address"), showEndpoint),
            _infoRow(getLocalText.s("Port"), port),
            _infoRow(getLocalText.s("Node"), node),
            _infoRow(getLocalText.s("Seen as"), seen),
            _infoRow(getLocalText.s("Endpoint ping"), ping),
            _infoRow(getLocalText.s("Tunnel ping"), tunPing),
            _infoRow(getLocalText.s("Loss"), loss),
            _infoRow(getLocalText.s("Speed"), speed),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _adding == null && !_running && ip.isNotEmpty && port.isNotEmpty
                        ? () => _addEndpoint(ip, port, title, protocol: _protocol)
                        : null,
                    child: _adding == endpoint
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(getLocalText.s("Add to servers")),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _adding == null && !_running && ip.isNotEmpty && port.isNotEmpty
                      ? () => _copyConfig(ip, port, protocol: _protocol)
                      : null,
                  child: Text(getLocalText.s("Copy config")),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScanForm() {
    final isMasque = _protocol.startsWith('masque');
    final isAwg = _protocol == 'awg' || _protocol == 'awg31';
    final protocolOptions = _protocols
        .map((e) => (e.$1, _protocolLabel(e.$1)))
        .toList(growable: false);
    final presetOptions = _presets
        .map((id) => (id, _presetLabel(id)))
        .toList(growable: false);
    final sweepOptions = [
      ('', getLocalText.s("Off")),
      ('open', getLocalText.s("Open")),
      ('all', getLocalText.s("All")),
    ];
    final bestOptions = [
      ('ping', getLocalText.s("Ping")),
      ('speed', getLocalText.s("Speed")),
    ];
    final innerOptions =
        _innerProtos.map((id) => (id, _protocolLabel(id))).toList(growable: false);
    final i1Options =
        _i1Protos.map((id) => (id, _i1Label(id))).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(getLocalText.s("Scan type")),
        _choiceWrap(presetOptions, _preset, (v) => _preset = v),
        const SizedBox(height: 10),
        _sectionTitle(getLocalText.s("Protocol")),
        _choiceWrap(protocolOptions, _protocol, (v) => _protocol = v),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(getLocalText.s("IPv6")),
          value: _ipv6,
          onChanged: (v) => setState(() => _ipv6 = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(getLocalText.s("Speed test")),
          value: _speedTest || _bestBy == 'speed',
          onChanged: (v) => setState(() => _speedTest = v),
        ),
        const SizedBox(height: 4),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Text(getLocalText.s("Advanced")),
          initiallyExpanded: false,
          children: [
            _sectionTitle(getLocalText.s("Ports")),
            _field(getLocalText.s("Port"), _port, numeric: true, hint: getLocalText.s("0 means auto")),
            _choiceWrap(sweepOptions, _sweepPorts, (v) => _sweepPorts = v),
            const SizedBox(height: 10),
            _sectionTitle(getLocalText.s("Scan settings")),
            Row(
              children: [
                Expanded(child: _field(getLocalText.s("Timeout"), _timeout, numeric: true)),
                const SizedBox(width: 8),
                Expanded(child: _field(getLocalText.s("Jobs"), _jobs, numeric: true)),
              ],
            ),
            Row(
              children: [
                Expanded(child: _field(getLocalText.s("Tunnel pings"), _tunnelPings, numeric: true)),
                const SizedBox(width: 8),
                Expanded(child: _field(getLocalText.s("Ping target"), _pingTarget)),
              ],
            ),
            _sectionTitle(getLocalText.s("Best endpoint by")),
            _choiceWrap(bestOptions, _bestBy, (v) => _bestBy = v),
            const SizedBox(height: 10),
            _field(getLocalText.s("Custom target"), _customTarget),
            const SizedBox(height: 6),
            _sectionTitle(getLocalText.s("Filters")),
            _field(getLocalText.s("Include nodes"), _includeNodes),
            _field(getLocalText.s("Exclude nodes"), _excludeNodes),
            _field(getLocalText.s("Include countries"), _includeCountries),
            _field(getLocalText.s("Exclude countries"), _excludeCountries),
            const SizedBox(height: 6),
            _sectionTitle(getLocalText.s("Config")),
            Row(
              children: [
                Expanded(child: _field(getLocalText.s("MTU"), _mtu, numeric: true)),
                const SizedBox(width: 8),
                Expanded(child: _field(getLocalText.s("DNS"), _dns)),
              ],
            ),
            const SizedBox(height: 6),
            _sectionTitle(getLocalText.s("WARP in WARP")),
            _field(getLocalText.s("Through endpoint"), _through),
            _choiceWrap(innerOptions, _innerProto, (v) => _innerProto = v),
            if (isAwg) ...[
              const SizedBox(height: 10),
              _sectionTitle(getLocalText.s("AWG parameters")),
              Row(
                children: [
                  Expanded(child: _field(getLocalText.s("Junk count"), _awgJc, numeric: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _field(getLocalText.s("Junk min"), _awgJmin, numeric: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _field(getLocalText.s("Junk max"), _awgJmax, numeric: true)),
                ],
              ),
              _field(getLocalText.s("I1"), _awgI1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(getLocalText.s("Auto I1")),
                value: _awgAutoI1,
                onChanged: (v) => setState(() => _awgAutoI1 = v),
              ),
              if (_awgAutoI1) _choiceWrap(i1Options, _awgGenI1, (v) => _awgGenI1 = v),
            ],
            if (isMasque) ...[
              const SizedBox(height: 10),
              _sectionTitle(getLocalText.s("MASQUE")),
              _field(getLocalText.s("MASQUE SNI"), _masqueSni),
              _field(getLocalText.s("MASQUE attempts"), _masqueAttempts, numeric: true),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildSniForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(getLocalText.s("SNI domains"),
            style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final d in _allSniDomains)
              FilterChip(
                label: Text(d),
                selected: _selectedSnis.contains(d),
                onSelected: _running
                    ? null
                    : (v) => setState(() {
                          if (v) {
                            _selectedSnis.add(d);
                          } else {
                            _selectedSnis.remove(d);
                          }
                        }),
                onDeleted: (_running || !_customSnis.contains(d))
                    ? null
                    : () => _removeCustomSni(d),
                deleteButtonTooltipMessage: getLocalText.s("Remove domain"),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _customSni,
                enabled: !_running,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addCustomSni(),
                decoration: InputDecoration(
                  labelText: getLocalText.s("Custom SNI domain"),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              onPressed: _running ? null : _addCustomSni,
              icon: const Icon(Icons.add),
              tooltip: getLocalText.s("Add domain"),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(getLocalText.s("Add automatically after scan")),
          value: _autoAddSni,
          onChanged: _running
              ? null
              : (v) {
                  setState(() => _autoAddSni = v);
                  unawaited(_saveForm());
                },
        ),
      ],
    );
  }

  Widget _buildSniResults() {
    final results =
        (_status['sni_results'] as List?)?.cast<dynamic>() ?? const [];
    if (results.isEmpty) return const SizedBox.shrink();
    final working = _workingSniResults(_status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(getLocalText.s("SNI results"),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        if (working.isNotEmpty) ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _addingAllSnis || _running
                  ? null
                  : () => unawaited(_addAllWorkingSnis()),
              icon: _addingAllSnis
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.playlist_add_check),
              label: Text(getLocalText.s("Add all working to servers")),
            ),
          ),
          const SizedBox(height: 8),
        ],
        for (final raw in results)
          if (raw is Map)
            Builder(builder: (context) {
              final m = raw.cast<String, dynamic>();
              final sni = (m['sni'] ?? '').toString();
              final working = m['working'];
              final total = m['total'];
              final best = (m['best'] ?? '').toString();
              final ip = (m['best_ip'] ?? '').toString();
              final port = (m['best_port'] ?? '').toString();
              final node = _joinParts([m['node'], m['node_country']]);
              final ping = _numText(m['ping_ms'], 'ms');
              final tunPing = _numText(m['tun_ping_ms'], 'ms');
              final loss = _numText(m['loss_pct'], '%');
              final ok = m['ok'] == true;
              final err = (m['error'] ?? '').toString();
              final subtitle = [
                '$working / $total',
                if (best.isNotEmpty) best,
                if (node.isNotEmpty) node,
                if (ping.isNotEmpty) ping,
                if (tunPing.isNotEmpty) tunPing,
                if (loss.isNotEmpty) loss,
              ].join('  •  ');
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(sni,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w600)),
                          ),
                          Icon(ok ? Icons.check_circle : Icons.cancel,
                              color: ok ? Colors.green : Colors.red),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                      if (err.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(err,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                        ),
                      if (ok && ip.isNotEmpty && port.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: _adding == null && !_running
                                    ? () => _addEndpoint(
                                        ip, port, sni,
                                        protocol: 'masque-h2', masqueSni: sni)
                                    : null,
                                child: _adding == sni
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Text(getLocalText.s("Add to servers")),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _running
                                  ? null
                                  : () {
                                      _masqueSni.text = sni;
                                      _protocol = 'masque-h2';
                                      _sniMode = false;
                                      unawaited(_saveForm());
                                      setState(() {});
                                    },
                              child: Text(getLocalText.s("Use SNI")),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
      ],
    );
  }

  bool get _running {
    final state = (_status['state'] ?? 'idle').toString();
    return _starting ||
        state == 'scanning' ||
        state == 'starting' ||
        state == 'registering';
  }

  Widget _buildStatus() {
    final state = (_status['state'] ?? 'idle').toString();
    final error = (_status['error'] ?? '').toString();
    final phase = (_status['phase'] ?? '').toString();
    final currentSni = (_status['current_sni'] ?? '').toString();
    final done = (_status['done'] as num?)?.toInt() ?? 0;
    final total = (_status['total'] as num?)?.toInt() ?? 0;
    final running = _running;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_stateLabel(state), style: Theme.of(context).textTheme.titleMedium),
        if (running) ...[
          const SizedBox(height: 6),
          LinearProgressIndicator(value: total > 0 ? done / total : null),
          const SizedBox(height: 4),
          Text([
            _phaseLabel(phase),
            if (currentSni.isNotEmpty) currentSni,
            if (total > 0) '$done / $total',
          ].where((e) => e.isNotEmpty).join('  ')),
        ],
        if (error.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(error,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ],
    );
  }

  Widget _buildSummary() {
    final working = (_status['working_count'] as num?)?.toInt() ??
        ((_status['endpoints'] as List?)?.length ?? 0);
    final total = (_status['total_count'] as num?)?.toInt() ?? 0;
    final best = (_status['best'] ?? '').toString();
    final protoId = (_status['proto'] ?? '').toString();
    if (working == 0 && total == 0 && best.isEmpty) return const SizedBox.shrink();
    final parts = [
      if (protoId.isNotEmpty) _protocolLabel(protoId),
      if (total > 0) '$working / $total',
      if (best.isNotEmpty) best,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Text(parts.join('  •  '),
              style: Theme.of(context).textTheme.bodyMedium),
        ),
      ),
    );
  }

  Widget _buildScanResults() {
    final endpoints =
        (_status['endpoints'] as List?)?.cast<dynamic>() ?? const [];
    if (endpoints.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(getLocalText.s("No results yet. Run a scan.")),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(getLocalText.s("Results"),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final raw in endpoints)
          if (raw is Map) _endpointCard(raw.cast<String, dynamic>()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final running = _running;
    return Scaffold(
      appBar: AppBar(title: Text(getLocalText.s("WarpScout"))),
      body: ListView(
        padding: const EdgeInsets.all(12).withSafeBottom(context),
        children: [
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(getLocalText.s("WARP scan")),
                selected: !_sniMode,
                onSelected:
                    running ? null : (_) => setState(() => _sniMode = false),
              ),
              ChoiceChip(
                label: Text(getLocalText.s("MASQUE H2 SNI check")),
                selected: _sniMode,
                onSelected:
                    running ? null : (_) => setState(() => _sniMode = true),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: _sniMode ? _buildSniForm() : _buildScanForm(),
            ),
          ),
          const SizedBox(height: 10),
          _buildStatus(),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _starting || running ? null : _start,
                  icon: const Icon(Icons.search),
                  label: Text(getLocalText.s("Start scan")),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: running ? _stop : null,
                icon: const Icon(Icons.stop),
                label: Text(getLocalText.s("Stop")),
              ),
            ],
          ),
          _buildSummary(),
          if (_sniMode) _buildSniResults() else _buildScanResults(),
        ],
      ),
    );
  }
}

const List<(String, String)> _protocols = [
  ('wg', 'WG'),
  ('awg', 'AWG'),
  ('awg31', 'AWG 3.1'),
  ('masque', 'MASQUE H3'),
  ('masque-h2', 'MASQUE H2'),
];
const List<String> _presets = ['standard', 'durable', 'full'];
const List<String> _innerProtos = ['wg', 'awg', 'awg31'];
const List<String> _i1Protos = ['quic', 'dns', 'sip', 'stun', 'random'];

String _i1Label(String id) => switch (id) {
      'quic' => getLocalText.s("QUIC"),
      'dns' => getLocalText.s("DNS"),
      'sip' => getLocalText.s("SIP"),
      'stun' => getLocalText.s("STUN"),
      _ => getLocalText.s("Random"),
    };
