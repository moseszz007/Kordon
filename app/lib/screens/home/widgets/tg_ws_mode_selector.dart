import 'dart:async';

import 'package:flutter/material.dart';

import '../../../controllers/home_controller.dart';
import '../../../services/l10n/locale_controller.dart';
import '../../../services/settings_storage.dart';

/// Simple connection-mode picker for the home screen:
/// 0 = VPN, 1 = VPN + Telegram WS, 2 = Telegram WS only.
class TgWsModeSelector extends StatefulWidget {
  const TgWsModeSelector({super.key, required this.controller});

  final HomeController controller;

  @override
  State<TgWsModeSelector> createState() => _TgWsModeSelectorState();
}

class _TgWsModeSelectorState extends State<TgWsModeSelector> {
  int _mode = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    var ws = false;
    var only = false;
    try {
      ws = await SettingsStorage.getNativeBool(NativePrefsKeys.tgWsProxy);
      only = await SettingsStorage.getNativeBool(NativePrefsKeys.tgWsOnly);
    } catch (_) {
      // Tests and early startup may not have the native channel yet.
    }
    if (!mounted) return;
    setState(() {
      _mode = !ws ? 0 : (only ? 2 : 1);
      _loaded = true;
    });
  }

  Future<void> _setMode(int mode) async {
    if (!_loaded || mode == _mode) return;
    setState(() => _mode = mode);
    final ws = mode != 0;
    final only = mode == 2;
    try {
      await SettingsStorage.setNativeBool(NativePrefsKeys.tgWsProxy, ws);
      await SettingsStorage.setNativeBool(NativePrefsKeys.tgWsOnly, only);
      widget.controller.markConfigChangedNeedRestart();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            getLocalText.s("Connection mode"),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: Text(getLocalText.s("VPN")),
                selected: _mode == 0,
                onSelected: _loaded ? (_) => unawaited(_setMode(0)) : null,
              ),
              ChoiceChip(
                label: Text(getLocalText.s("VPN + Telegram WS")),
                selected: _mode == 1,
                onSelected: _loaded ? (_) => unawaited(_setMode(1)) : null,
              ),
              ChoiceChip(
                label: Text(getLocalText.s("Telegram WS")),
                selected: _mode == 2,
                onSelected: _loaded ? (_) => unawaited(_setMode(2)) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
