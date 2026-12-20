import 'package:flutter/material.dart';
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

// ── Fake services that return realistic WiFi data ──

class FakeWifiInfoService extends WifiInfoService {
  FakeWifiInfoService() : super();

  @override
  Future<WifiInfo?> getCurrentWifiInfo() async {
    return const WifiInfo(
      ssid: 'TestNetwork-5G',
      bssid: '00:11:22:33:44:55',
      rssi: -52,
      rssiEstimated: true,
      frequency: 5180,
      channel: 36,
      linkSpeed: 866,
      security: 'WPA3',
      txLinkSpeed: 400,
      rxLinkSpeed: 866,
      ipAddress: '192.168.1.42',
    );
  }

  @override
  Future<int?> getChannelCongestion() async => 2;
}

class FakePingService extends PingService {
  @override
  Future<PingResult> measureLatency({
    String host = '8.8.8.8',
    int count = 5,
  }) async {
    return const PingResult(
      averageLatency: 14.2,
      sent: 3,
      received: 3,
      jitter: 2.3,
    );
  }
}

class FakeDnsService extends DnsService {
  @override
  Future<List<DnsResult>> measureMultipleDns() async {
    return [
      DnsResult(hostname: 'google.com', resolutionTimeMs: 12),
      DnsResult(hostname: 'cloudflare.com', resolutionTimeMs: 8),
      DnsResult(hostname: 'amazon.com', resolutionTimeMs: 22),
      DnsResult(hostname: 'facebook.com', resolutionTimeMs: 18),
    ];
  }
}

// ── Test helpers ──

/// Pump frames for [duration] without waiting for animations to settle.
/// Needed because the dashboard has continuous streaming providers that
/// prevent pumpAndSettle from ever completing.
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final end = tester.binding.clock.now().add(duration);
  while (tester.binding.clock.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Build the app with fake WiFi/ping/DNS data injected via provider overrides.
Widget buildTestApp() {
  return ProviderScope(
    overrides: [
      wifiInfoServiceProvider.overrideWithValue(FakeWifiInfoService()),
      pingServiceProvider.overrideWithValue(FakePingService()),
      dnsServiceProvider.overrideWithValue(FakeDnsService()),
    ],
    child: const WifiMeasureApp(),
  );
}

/// Build the app without overrides (real services — will show disconnected on simulator).
Widget buildRealApp() {
  return const ProviderScope(child: WifiMeasureApp());
}

// ── Tests ──

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Connected flow (mock WiFi data)', () {
    testWidgets('Dashboard shows all metric cards with live data',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await pumpFor(tester, const Duration(seconds: 5));

      // App header
      expect(find.text('WiFi Vitals'), findsWidgets);

      // Network badge with SSID
      expect(find.text('TestNetwork-5G'), findsOneWidget);
      debugPrint('✓ Dashboard: network badge shows SSID');

      // Signal hero should show RSSI value (with ~ prefix because rssiEstimated=true)
      expect(find.text('~-52'), findsOneWidget);
      debugPrint('✓ Dashboard: signal hero shows ~-52 dBm');

      // Metric card labels are rendered uppercase
      expect(find.text('LATENCY', skipOffstage: false), findsOneWidget);
      expect(find.text('JITTER', skipOffstage: false), findsOneWidget);
      expect(find.text('PKT LOSS', skipOffstage: false), findsOneWidget);
      expect(find.text('RX SPEED', skipOffstage: false), findsOneWidget);
      expect(find.text('TX SPEED', skipOffstage: false), findsOneWidget);
      debugPrint('✓ Dashboard: all 5 metric card labels present');

      // Metric values are rendered inside RichText TextSpan (not plain Text),
      // so we verify them via byWidgetPredicate checking for RichText content.
      bool richTextContains(String text) {
        return find.byWidgetPredicate(
          (w) {
            if (w is RichText) {
              return w.text.toPlainText().contains(text);
            }
            return false;
          },
          skipOffstage: false,
        ).evaluate().isNotEmpty;
      }

      expect(richTextContains('14'), isTrue, reason: 'Latency value 14');
      expect(richTextContains('866'), isTrue, reason: 'Rx Speed value 866');
      expect(richTextContains('400'), isTrue, reason: 'Tx Speed value 400');
      debugPrint('✓ Dashboard: metric values present in RichText');

      // Stability card should show collecting or a score
      final hasStability = find.text('Stability').evaluate().isNotEmpty ||
          find.textContaining('Collecting').evaluate().isNotEmpty ||
          find.text('STABILITY').evaluate().isNotEmpty;
      expect(hasStability, isTrue);
      debugPrint('✓ Dashboard: stability card present');
    });

    testWidgets('Dashboard signal hero tap shows explanation sheet',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await pumpFor(tester, const Duration(seconds: 5));

      // Tap 'What does this mean?' on signal hero (always visible)
      await tester.tap(find.text('What does this mean?'));
      await pumpFor(tester, const Duration(seconds: 1));

      // Explanation sheet should show signal info
      expect(find.text('Signal Strength'), findsOneWidget);
      expect(find.textContaining('-52 dBm'), findsWidgets);
      debugPrint('✓ Dashboard: signal explanation sheet opens with RSSI value');

      // Dismiss
      await tester.tapAt(const Offset(200, 50));
      await pumpFor(tester, const Duration(milliseconds: 500));
    });

    testWidgets('Diagnostics shows all sections with mock data',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await pumpFor(tester, const Duration(seconds: 4));

      // Navigate to Diagnostics
      await tester.tap(find.text('Diagnostics'));
      await pumpFor(tester, const Duration(seconds: 3));

      // Network details with actual values
      expect(find.text('NETWORK DETAILS'), findsOneWidget);
      expect(find.text('TestNetwork-5G', skipOffstage: false), findsWidgets); // badge + diag row
      expect(find.text('00:11:22:33:44:55'), findsOneWidget);
      expect(find.text('WPA3'), findsOneWidget);
      expect(find.text('192.168.1.42'), findsOneWidget);
      debugPrint('✓ Diagnostics: network details populated');

      // Connection quality with values
      expect(find.text('CONNECTION QUALITY'), findsOneWidget);
      expect(find.text('Packet Loss'), findsOneWidget);
      expect(find.text('Jitter'), findsOneWidget);
      expect(find.text('Latency'), findsOneWidget);
      debugPrint('✓ Diagnostics: connection quality rows present');

      // DNS resolution with fake data
      expect(find.text('DNS RESOLUTION'), findsOneWidget);
      expect(find.text('google'), findsOneWidget);
      expect(find.text('cloudflare'), findsOneWidget);
      expect(find.text('amazon'), findsOneWidget);
      expect(find.text('facebook'), findsOneWidget);
      debugPrint('✓ Diagnostics: DNS resolution bars rendered');
    });

    testWidgets('Heatmap tab empty state and calibration', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await pumpFor(tester, const Duration(seconds: 3));

      // Navigate to Heatmap
      await tester.tap(find.text('Heatmap'));
      await pumpFor(tester, const Duration(seconds: 2));

      // Empty state
      expect(find.text('No surveys yet'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      expect(find.byIcon(Icons.straighten_rounded), findsOneWidget);
      debugPrint('✓ Heatmap: empty state rendered');

      // Open calibration sheet
      await tester.tap(find.byIcon(Icons.straighten_rounded));
      await pumpFor(tester, const Duration(seconds: 1));

      expect(find.byType(Slider), findsOneWidget);
      debugPrint('✓ Heatmap: calibration sheet with slider opened');

      // Dismiss
      await tester.tapAt(const Offset(200, 50));
      await pumpFor(tester, const Duration(seconds: 1));
    });

    testWidgets('Heatmap FAB opens calibration on first use', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await pumpFor(tester, const Duration(seconds: 3));

      await tester.tap(find.text('Heatmap'));
      await pumpFor(tester, const Duration(seconds: 2));

      // Tap FAB
      await tester.tap(find.byIcon(Icons.add_rounded));
      await pumpFor(tester, const Duration(seconds: 2));

      // Should show calibration (first use) or recording screen
      final showedCalibration = find.byType(Slider).evaluate().isNotEmpty;
      final showedRecording =
          find.text('Steps').evaluate().isNotEmpty ||
              find.text('Points').evaluate().isNotEmpty;
      expect(
        showedCalibration || showedRecording,
        isTrue,
        reason: 'FAB should open calibration or recording screen',
      );
      debugPrint(
        '✓ Heatmap FAB: ${showedCalibration ? "calibration" : "recording"} opened',
      );
    });

    testWidgets('About screen content and changelog', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await pumpFor(tester, const Duration(seconds: 3));

      // Navigate to About
      await tester.tap(find.text('About'));
      await pumpFor(tester, const Duration(seconds: 2));

      expect(find.text('About This Project'), findsOneWidget);
      expect(find.text('Changelog'), findsOneWidget);
      expect(find.text('Support on Ko-fi'), findsOneWidget);
      expect(
        find.textContaining('WiFi Vitals started as a personal project'),
        findsOneWidget,
      );
      debugPrint('✓ About: all content rendered');

      // Open changelog
      await tester.tap(find.text('Changelog'));
      await pumpFor(tester, const Duration(seconds: 1));

      final hasChangelog =
          find.textContaining('Changelog').evaluate().length > 1 ||
              find.byType(BottomSheet).evaluate().isNotEmpty;
      expect(hasChangelog, isTrue);
      debugPrint('✓ About: changelog sheet opened');

      // Dismiss
      await tester.tapAt(const Offset(200, 50));
      await pumpFor(tester, const Duration(seconds: 1));
    });

    testWidgets('Full swipe navigation across all tabs', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await pumpFor(tester, const Duration(seconds: 4));

      // Start on Dashboard — verify connected state
      expect(find.text('TestNetwork-5G'), findsWidgets);
      debugPrint('✓ Swipe: starting on Dashboard (connected)');

      // Swipe left → Diagnostics
      await tester.fling(
        find.byType(PageView),
        const Offset(-300, 0),
        1000,
      );
      await pumpFor(tester, const Duration(seconds: 2));
      expect(find.text('NETWORK DETAILS'), findsOneWidget);
      debugPrint('✓ Swipe: → Diagnostics');

      // Swipe left → Heatmap
      await tester.fling(
        find.byType(PageView),
        const Offset(-300, 0),
        1000,
      );
      await pumpFor(tester, const Duration(seconds: 1));
      expect(find.text('No surveys yet'), findsOneWidget);
      debugPrint('✓ Swipe: → Heatmap');

      // Swipe left → About
      await tester.fling(
        find.byType(PageView),
        const Offset(-300, 0),
        1000,
      );
      await pumpFor(tester, const Duration(seconds: 1));
      expect(find.text('About This Project'), findsOneWidget);
      debugPrint('✓ Swipe: → About');

      // Swipe right 3 times → back to Dashboard
      for (var i = 0; i < 3; i++) {
        await tester.fling(
          find.byType(PageView),
          const Offset(300, 0),
          1000,
        );
        await pumpFor(tester, const Duration(milliseconds: 500));
      }

      expect(find.text('TestNetwork-5G'), findsWidgets);
      debugPrint('✓ Swipe: ← back to Dashboard');
    });
  });

  group('Disconnected flow (no WiFi)', () {
    testWidgets('Dashboard shows disconnected state on simulator',
        (tester) async {
      await tester.pumpWidget(buildRealApp());
      await pumpFor(tester, const Duration(seconds: 8));

      final hasLoading = find.text('Measuring WiFi...').evaluate().isNotEmpty;
      final hasDisconnected =
          find.text('No WiFi Connection').evaluate().isNotEmpty;
      expect(
        hasLoading || hasDisconnected,
        isTrue,
        reason: 'Dashboard should show loading or disconnected on simulator',
      );
      debugPrint(
        '✓ Disconnected: ${hasDisconnected ? "shows No WiFi" : "still loading"}',
      );
    });
  });
}
