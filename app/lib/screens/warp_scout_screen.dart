import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../controllers/home_controller.dart';
import '../controllers/subscription_controller.dart';
import '../services/l10n/locale_controller.dart';
import '../services/subscription/auto_updater.dart';
import '../services/warpscout_service.dart';
import '../widgets/safe_bottom.dart';
import 'subscriptions_screen.dart';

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

/// Embedded WarpScout scanner: runs the bundled vernette/warpscout CLI and
/// lets the user add any working WARP endpoint to LxBox servers directly.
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
  Timer? _timer;
  Map<String, dynamic> _status = const {};
  bool _starting = false;
  bool _sniMode = false;
  String? _adding;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_refresh()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final raw = await _vpn.status();
      if (raw == null || raw.isEmpty || !mounted) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      setState(() => _status = m);
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_starting) return;
    if (_sniMode && _selectedSnis.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(getLocalText.s("Select at least one SNI"))));
      return;
    }
    setState(() => _starting = true);
    try {
      final raw = _sniMode
          ? await _vpn.startSni(_selectedSnis.join(','))
          : await _vpn.start();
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

  Future<void> _add(Map<String, dynamic> ep) async {
    final name = (ep['endpoint'] ?? '').toString();
    if (name.isEmpty || _adding != null) return;
    await _addEndpoint(
      (ep['ip'] ?? '').toString(),
      (ep['port'] ?? '').toString(),
      name,
    );
  }

  Future<void> _addEndpoint(String ip, String port, String name) async {
    if (ip.isEmpty || port.isEmpty || _adding != null) return;
    setState(() => _adding = name);
    try {
      final raw = await _vpn.config(ip, port);
      final res = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      if (res == null || res['ok'] != true) {
        final fallbackErr = getLocalText.s("WarpScout config failed");
        final err = res == null
            ? fallbackErr
            : (res['error'] ?? fallbackErr).toString();
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err)));
        return;
      }
      final cfg = (res['config'] ?? '').toString();
      final b64 = base64Url.encode(utf8.encode(cfg.trim())).replaceAll('=', '');
      final link = 'lxbox://node/$b64';
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SubscriptionsScreen(
          subController: widget.subController,
          homeController: widget.homeController,
          autoUpdater: widget.autoUpdater,
          link: link,
        ),
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _adding = null);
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

  @override
  Widget build(BuildContext context) {
    final state = (_status['state'] ?? 'idle').toString();
    final error = (_status['error'] ?? '').toString();
    final phase = (_status['phase'] ?? '').toString();
    final currentSni = (_status['current_sni'] ?? '').toString();
    final done = (_status['done'] as num?)?.toInt() ?? 0;
    final total = (_status['total'] as num?)?.toInt() ?? 0;
    final endpoints = (_status['endpoints'] as List?)?.cast<dynamic>() ?? const [];
    final sniResults = (_status['sni_results'] as List?)?.cast<dynamic>() ?? const [];
    final running = state == 'scanning' || state == 'starting' || state == 'registering';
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
                onSelected: running ? null : (_) => setState(() => _sniMode = false),
              ),
              ChoiceChip(
                label: Text(getLocalText.s("MASQUE H2 SNI check")),
                selected: _sniMode,
                onSelected: running ? null : (_) => setState(() => _sniMode = true),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(_stateLabel(state), style: Theme.of(context).textTheme.titleMedium),
          if (running) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: total > 0 ? done / total : null),
            const SizedBox(height: 4),
            Text([phase, if (currentSni.isNotEmpty) currentSni, '$done / $total']
                .where((e) => e.isNotEmpty)
                .join('  ')),
          ],
          if (error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (_sniMode) ...[
            const SizedBox(height: 10),
            Text(getLocalText.s("Russian SNI domains"),
                style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final d in _sniDomains)
                  FilterChip(
                    label: Text(d),
                    selected: _selectedSnis.contains(d),
                    onSelected: running
                        ? null
                        : (v) => setState(() {
                              if (v) {
                                _selectedSnis.add(d);
                              } else {
                                _selectedSnis.remove(d);
                              }
                            }),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _starting || running ? null : _start,
                icon: const Icon(Icons.search),
                label: Text(_sniMode
                    ? getLocalText.s("Check SNI")
                    : getLocalText.s("Scan WARP endpoints")),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: running ? _stop : null,
                icon: const Icon(Icons.stop),
                label: Text(getLocalText.s("Stop")),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_sniMode && sniResults.isNotEmpty) ...[
            Text(getLocalText.s("SNI results"),
                style: Theme.of(context).textTheme.titleMedium),
            for (final raw in sniResults)
              if (raw is Map)
                Card(
                  child: ListTile(
                    title: Text((raw['sni'] ?? '').toString()),
                    subtitle: Text(
                        '${raw['working'] ?? 0} / ${raw['total'] ?? 0}  •  ${raw['best'] ?? ''}'),
                    trailing: (raw['ok'] == true)
                        ? const Icon(Icons.check_circle, color: Colors.green)
                        : const Icon(Icons.cancel, color: Colors.red),
                  ),
                ),
          ],
          if (!_sniMode && endpoints.isNotEmpty) ...[
            for (final raw in endpoints)
              if (raw is Map)
                Card(
                  child: ListTile(
                    title: Text((raw['endpoint'] ?? '').toString()),
                    subtitle: Text([
                      if ((raw['node'] ?? '').toString().isNotEmpty)
                        (raw['node'] ?? '').toString(),
                      if (raw['ping_ms'] != null) '${raw['ping_ms']} ms',
                      if (raw['tun_ping_ms'] != null) 'tun ${raw['tun_ping_ms']} ms',
                      if (raw['loss_pct'] != null) 'loss ${raw['loss_pct']}%',
                    ].join('  ')),
                    trailing: _adding == raw['endpoint']?.toString()
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : FilledButton(
                            onPressed: _adding == null
                                ? () => _add(raw.cast<String, dynamic>())
                                : null,
                            child: Text(getLocalText.s("Add to servers")),
                          ),
                  ),
                ),
          ],
          if (!_sniMode && endpoints.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(getLocalText.s("No results yet. Run a scan.")),
            ),
        ],
      ),
    );
  }
}
