import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:wifi_measure/app.dart';
import 'package:wifi_measure/data/models/ping_result.dart';
import 'package:wifi_measure/data/services/dns_service.dart';
import 'package:wifi_measure/data/services/ping_service.dart';
import 'package:wifi_measure/data/services/service_providers.dart';
import 'package:wifi_measure/features/diagnostics/presentation/diagnostics_screen.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

import 'heatmap/home_on_screen.dart';
import 'heatmap/survey_fakes.dart';
import 'pictures.dart';

class _Ping extends PingService {
  @override
  Future<PingResult> measureLatency(
          {String host = '8.8.8.8', int count = 5}) async =>
      PingResult(
          averageLatency: 12, jitter: 2, sent: count, received: count);
}

class _Dns extends DnsService {
  @override
  Future<List<DnsResult>> measureMultipleDns() async =>
      const [DnsResult(hostname: 'google.com', resolutionTimeMs: 12)];
}

/// The bar at the bottom, and what is behind it.
void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'WiFi Vitals',
      packageName: 'app',
      version: '1.1.0',
      buildNumber: '5',
      buildSignature: '',
    );
    return loadFonts();
  });

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> open(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async => <int, int>{},
    );
    usePhoneScreen(tester);
    final db = MemoryDatabase();
    await addHome(db);
    await tester.pumpWidget(photographed(ProviderScope(
      overrides: [
        wifiInfoServiceProvider.overrideWithValue(FakeWifi()),
        pingServiceProvider.overrideWithValue(_Ping()),
        dnsServiceProvider.overrideWithValue(_Dns()),
        heatmapDatabaseProvider.overrideWithValue(db),
      ],
      child: const WifiMeasureApp(),
    )));
    await wait(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  }

  testWidgets('the app opens with the dashboard, in the middle',
      (tester) async {
    await open(tester);
    expect(find.text('LATENCY'), findsOneWidget);
    double x(String name) => tester.getCenter(find.text(name)).dx;
    expect(x('Maps'), lessThan(x('Dashboard')));
    expect(x('Dashboard'), closeTo(180, 1));
    expect(x('Diagnostics'), greaterThan(x('Dashboard')));
    await saveScreen(tester, 'sections_dashboard');

    await tester.tap(find.text('Maps'));
    await wait(tester);
    expect(find.text('New map'), findsOneWidget);
    expect(find.text('2 floors, 7 rooms'), findsOneWidget);
    await saveScreen(tester, 'sections_maps');

    // Past the dashboard.
    await tester.tap(find.text('Diagnostics'));
    await wait(tester);
    expect(find.text('DNS LOOKUP'), findsOneWidget);
    await saveScreen(tester, 'sections_diagnostics');
    await close(tester);
  });

  testWidgets('a swipe changes the section too', (tester) async {
    await open(tester);
    await tester.fling(find.text('LATENCY'), const Offset(300, 0), 1000);
    await wait(tester);
    expect(find.text('New map'), findsOneWidget);
    await close(tester);
  });

  testWidgets('about the app is behind the i', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('About the app'));
    await wait(tester);
    expect(find.text('What\'s new'), findsOneWidget);
    expect(find.text('Version 1.1.0 (5)'), findsOneWidget);
    await saveScreen(tester, 'sections_about');

    final opened = <Object?>[];
    const browser = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(browser,
        (call) async {
      opened.add((call.arguments as Map)['url']);
      return true;
    });
    await tester.tap(find.text('Privacy policy'));
    await wait(tester);
    expect(opened, ['https://luzgan.github.io/wifi-vitals/']);

    await tester.tap(find.byTooltip('Back'));
    await wait(tester);
    expect(find.text('LATENCY'), findsOneWidget);
    await close(tester);
  });
}
