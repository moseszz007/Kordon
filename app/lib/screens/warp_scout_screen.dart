import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../controllers/home_controller.dart';
import '../controllers/subscription_controller.dart';
import '../services/l10n/locale_controller.dart';
import '../services/subscription/auto_updater.dart';
import '../vpn/box_vpn_client.dart';
import 'subscriptions_screen.dart';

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
  final _vpn = BoxVpnClient();
  Timer? _timer;
  Map<String, dynamic> _status = const {};
  bool _starting = false;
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
      final raw = await _vpn.warpscoutStatus();
      if (raw == null || raw.isEmpty || !mounted) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      setState(() => _status = m);
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      final raw = await _vpn.warpscoutStart();
      if (raw != null && raw.isNotEmpty && mounted) {
        setState(() => _status = jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _stop() async {
    try {
      await _vpn.warpscoutStop();
    } catch (_) {}
    await _refresh();
  }

  Future<void> _add(Map<String, dynamic> ep) async {
    final name = '${ep['endpoint'] ?? ''}';
    if (name.isEmpty || _adding != null) return;
    setState(() => _adding = name);
    try {
      final ip = '${ep['ip'] ?? ''}';
      final port = '${ep['port'] ?? ''}';
      final raw = await _vpn.warpscoutConfig(ip, port);
      final res = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      if (res == null || res['ok'] != true) {
        final fallbackErr = getLocalText.s("WarpScout config failed");
        final err = res == null
            ? fallbackErr
            : '${res['error'] ?? fallbackErr}';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
        return;
      }
      final cfg = '${res['config'] ?? ''}';
      final b64 = base64Url
          .encode(utf8.encode(cfg.trim()))
          .replaceAll('=', '');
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
            .showSnackBar(SnackBar(content: Text('${e}')));
      }
    } finally {
      if (mounted) setState(() => _adding = null);
    }
  }

  String _stateLabel(String s) => switch (s) {
        'registering' => getLocalText.s("Registering WARP account..."),
        'scanning' => getLocalText.s("Scanning WARP endpoints..."),
        'done' => getLocalText.s("Scan complete"),
        'error' => getLocalText.s("Scan error"),
        _ => getLocalText.s("Ready to scan"),
      };

  @override
  Widget build(BuildContext context) {
    final state = '${_status['state'] ?? 'idle'}';
    final error = '${_status['error'] ?? ''}';
    final phase = '${_status['phase'] ?? ''}';
    final done = (_status['done'] as num?)?.toInt() ?? 0;
    final total = (_status['total'] as num?)?.toInt() ?? 0;
    final endpoints = (_status['endpoints'] as List?)?.cast<dynamic>() ?? const [];
    final running = state == 'scanning' || state == 'starting' || state == 'registering';
    return Scaffold(
      appBar: AppBar(title: Text(getLocalText.s("WarpScout"))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(_stateLabel(state), style: Theme.of(context).textTheme.titleMedium),
          if (running) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: total > 0 ? done / total : null),
            const SizedBox(height: 4),
            Text('$phase  $done / $total'),
          ],
          if (error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _starting || running ? null : _start,
                icon: const Icon(Icons.search),
                label: Text(getLocalText.s("Scan WARP endpoints")),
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
          if (endpoints.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(getLocalText.s("No results yet. Run a scan.")),
            ),
          for (final raw in endpoints)
            if (raw is Map)
              Card(
                child: ListTile(
                  title: Text('${raw['endpoint'] ?? ''}'),
                  subtitle: Text([
                    if ('${raw['node'] ?? ''}'.isNotEmpty) '${raw['node']}',
                    if (raw['ping_ms'] != null) '${raw['ping_ms']} ms',
                    if (raw['tun_ping_ms'] != null) 'tun ${raw['tun_ping_ms']} ms',
                    if (raw['loss_pct'] != null) 'loss ${raw['loss_pct']}%',
                  ].join(' • ')),
                  trailing: _adding == '${raw['endpoint']}'
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : FilledButton(
                          onPressed: _adding == null ? () => _add(raw.cast<String, dynamic>()) : null,
                          child: Text(getLocalText.s("Add to servers")),
                        ),
                ),
              ),
        ],
      ),
    );
  }
}
