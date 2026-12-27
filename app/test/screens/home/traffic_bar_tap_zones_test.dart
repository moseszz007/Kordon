// ignore_for_file: depend_on_referenced_packages
@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lxbox/controllers/home_controller.dart';
import 'package:lxbox/models/home_state.dart';
import 'package:lxbox/screens/home/widgets/traffic_bar.dart';
import 'package:lxbox/services/l10n/locale_controller.dart';
import 'package:lxbox/services/settings_storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String tempRoot;
  _FakePathProvider(this.tempRoot);
  @override
  Future<String?> getApplicationSupportPath() async => '$tempRoot/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$tempRoot/docs';
}

class _PushCounter extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methods = MethodChannel('com.leadaxe.lxbox/methods');
  const ccStatus = MethodChannel('lxbox/cc/status');
  const ccGroups = MethodChannel('lxbox/cc/groups');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('traffic_bar_tap_');
    await Directory('${tempDir.path}/docs').create();
    await Directory('${tempDir.path}/support').create();
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    SettingsStorage.resetCacheForTesting();
    for (final ch in [methods, ccStatus, ccGroups]) {
      messenger.setMockMethodCallHandler(ch, (call) async => null);
    }
  });

  tearDown(() async {
    for (final ch in [methods, ccStatus, ccGroups]) {
      messenger.setMockMethodCallHandler(ch, null);
    }
    SettingsStorage.resetCacheForTesting();
    try {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    } on FileSystemException {
      // ignore
    }
  });

  Future<_PushCounter> pumpBar(WidgetTester tester, HomeController home) async {
    final observer = _PushCounter();
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: LocaleController.supportedLocales,
      navigatorObservers: [observer],
      home: Scaffold(
        body: TrafficBar(
          state: HomeState(
            traffic: const TrafficSnapshot(
              uploadTotal: 2048,
              uploadSpeed: 512,
              activeConnections: 5,
              connectionsIn: 3,
              connectionsOut: 2,
            ),
          ),
          controller: home,
        ),
      ),
    ));
    await tester.pump();
    observer.pushes = 0;
    return observer;
  }

  Future<void> closeAll(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('tap on arrows switches volume to speed and does not navigate',
      (tester) async {
    final home = HomeController();
    addTearDown(home.dispose);
    final observer = await pumpBar(tester, home);

    expect(find.text('2.0KB'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    expect(find.text('512 B/s'), findsOneWidget);
    expect(find.text('2.0KB'), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_downward));
    await tester.pump();
    expect(find.text('2.0KB'), findsOneWidget);

    expect(observer.pushes, 0);
    await closeAll(tester);
  });

  testWidgets('connection counters and long press do not navigate',
      (tester) async {
    final home = HomeController();
    addTearDown(home.dispose);
    final observer = await pumpBar(tester, home);

    await tester.tap(find.byIcon(Icons.link));
    await tester.pump(const Duration(milliseconds: 300));
    expect(observer.pushes, 0);
    expect(find.text('2.0KB'), findsOneWidget);

    await tester.longPress(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    expect(observer.pushes, 0);
    await closeAll(tester);
  });
}
