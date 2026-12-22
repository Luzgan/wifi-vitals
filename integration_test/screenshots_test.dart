import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wifi_measure/app.dart';
import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/data/models/ping_result.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/data/services/ping_service.dart';
import 'package:wifi_measure/data/services/dns_service.dart';
import 'package:wifi_measure/features/dashboard/providers/dashboard_providers.dart';
import 'package:wifi_measure/features/diagnostics/presentation/diagnostics_screen.dart';

// ── Fake services with realistic data for screenshots ──

class FakeWifiInfoService extends WifiInfoService {
  FakeWifiInfoService() : super();

  @override
  Future<WifiInfo?> getCurrentWifiInfo() async {
    return const WifiInfo(
      ssid: 'Home-Network-5G',
      bssid: 'A4:CF:12:B8:7E:3D',
      rssi: -47,
      frequency: 5240,
      channel: 48,
      linkSpeed: 866,
      security: 'WPA3',
      txLinkSpeed: 433,
      rxLinkSpeed: 866,
      maxTxLinkSpeed: 1200,
      maxRxLinkSpeed: 2402,
      wifiStandard: 'WiFi 6',
      ipAddress: '192.168.1.105',
    );
  }

  @override
  Future<int?> getChannelCongestion() async => 1;
}

class FakePingService extends PingService {
  @override
  Future<PingResult> measureLatency({
    String host = '8.8.8.8',
    int count = 5,
  }) async {
    return const PingResult(
      averageLatency: 11.4,
      sent: 3,
      received: 3,
      jitter: 1.8,
    );
  }
}

class FakeDnsService extends DnsService {
  @override
  Future<List<DnsResult>> measureMultipleDns() async {
    return [
      DnsResult(hostname: 'google.com', resolutionTimeMs: 8),
      DnsResult(hostname: 'cloudflare.com', resolutionTimeMs: 5),
      DnsResult(hostname: 'amazon.com', resolutionTimeMs: 18),
    ];
  }
}

// ── Helpers ──

const _outputDir = '/Users/lukasz/Projects/private/wifi_vitals/store/screenshots/ios';

Future<void> saveScreenshot(
  IntegrationTestWidgetsFlutterBinding binding,
  String name,
) async {
  final bytes = await binding.takeScreenshot(name);
  final file = File('$_outputDir/$name.png');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes);
  debugPrint('Saved: ${file.path}');
}

Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final end = tester.binding.clock.now().add(duration);
  while (tester.binding.clock.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget buildApp() {
  return ProviderScope(
    overrides: [
      wifiInfoServiceProvider.overrideWithValue(FakeWifiInfoService()),
      pingServiceProvider.overrideWithValue(FakePingService()),
      dnsServiceProvider.overrideWithValue(FakeDnsService()),
    ],
    child: const WifiMeasureApp(),
  );
}

// ── Screenshot capture test ──

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Capture store screenshots', (tester) async {
    await tester.pumpWidget(buildApp());
    // Let providers emit data (need enough ticks for stability score)
    await pumpFor(tester, const Duration(seconds: 12));

    // 1. Dashboard — connected with live metrics
    await saveScreenshot(binding, '01_dashboard');

    // 2. Tap signal hero explanation
    await tester.tap(find.text('What does this mean?'));
    await pumpFor(tester, const Duration(seconds: 1));
    await saveScreenshot(binding, '02_signal_explanation');

    // Dismiss sheet
    await tester.tapAt(const Offset(200, 50));
    await pumpFor(tester, const Duration(seconds: 1));

    // 3. Diagnostics tab
    await tester.tap(find.text('Diagnostics'));
    await pumpFor(tester, const Duration(seconds: 3));
    await saveScreenshot(binding, '03_diagnostics');

    // 4. Maps (empty state)
    await tester.tap(find.text('Maps'));
    await pumpFor(tester, const Duration(seconds: 1));
    await saveScreenshot(binding, '04_maps');

    // 5. About the app
    await tester.tap(find.byTooltip('About the app'));
    await pumpFor(tester, const Duration(seconds: 2));
    await saveScreenshot(binding, '05_about');
  });
}
