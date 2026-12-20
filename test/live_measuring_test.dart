import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_measure/core/theme/app_theme.dart';
import 'package:wifi_measure/data/models/ping_result.dart';
import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/data/services/dns_service.dart';
import 'package:wifi_measure/data/services/ping_service.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/features/dashboard/presentation/dashboard_screen.dart';
import 'package:wifi_measure/features/dashboard/presentation/widgets/connection_notices.dart';
import 'package:wifi_measure/features/dashboard/providers/dashboard_providers.dart';
import 'package:wifi_measure/features/diagnostics/presentation/diagnostics_screen.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

import 'heatmap/survey_fakes.dart';
import 'pictures.dart';

const _home = WifiInfo(
  ssid: 'Home',
  bssid: 'aa:bb:cc:dd:ee:ff',
  rssi: -54,
  frequency: 5180,
  channel: 36,
  linkSpeed: 866,
  security: 'WPA3',
  wifiStandard: 'WiFi 6 (802.11ax)',
  ipAddress: '192.168.1.20',
);

class _Wifi extends WifiInfoService {
  WifiInfo? info = _home;
  int? nearby = 2;
  int readings = 0;

  @override
  Future<WifiInfo?> getCurrentWifiInfo() async {
    readings++;
    return info;
  }

  @override
  Future<int?> getChannelCongestion() async => nearby;
}

class _Ping extends PingService {
  bool answers = true;
  int rounds = 0;

  @override
  Future<PingResult> measureLatency(
      {String host = '8.8.8.8', int count = 5}) async {
    rounds++;
    return answers
        ? PingResult(
            averageLatency: 14, jitter: 2.3, sent: count, received: count)
        : PingResult.noAnswer(count);
  }
}

class _Dns extends DnsService {
  int rounds = 0;

  @override
  Future<List<DnsResult>> measureMultipleDns() async {
    rounds++;
    return const [
      DnsResult(hostname: 'google.com', resolutionTimeMs: 12),
      DnsResult(hostname: 'cloudflare.com', resolutionTimeMs: 45),
      DnsResult(hostname: 'amazon.com', resolutionTimeMs: null),
    ];
  }
}

void main() {
  late _Wifi wifi;
  late _Ping ping;
  late _Dns dns;
  late HeatmapRecordingNotifier survey;
  LocationProblem? locationProblem;

  setUpAll(loadFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    wifi = _Wifi();
    ping = _Ping();
    dns = _Dns();
    locationProblem = null;
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    usePhoneScreen(tester);
    final db = MemoryDatabase();
    survey = HeatmapRecordingNotifier(
      db: db,
      wifiService: FakeWifi(),
      positionService: FakePosition(),
      keepScreenOn: (_) {},
    );
    await tester.pumpWidget(photographed(ProviderScope(
      overrides: [
        wifiInfoServiceProvider.overrideWithValue(wifi),
        pingServiceProvider.overrideWithValue(ping),
        dnsServiceProvider.overrideWithValue(dns),
        heatmapDatabaseProvider.overrideWithValue(db),
        heatmapRecordingProvider.overrideWith((ref) => survey),
        locationProblemProvider.overrideWith((ref) async => locationProblem),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: Scaffold(body: SafeArea(child: screen)),
      ),
    )));
    await tester.pump();
    await tester.pump();
  }

  /// Let [count] rounds pass.
  Future<void> rounds(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
    }
  }

  /// Take the screen away and let the last timer run out.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  void lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets('a hidden app does not measure', (tester) async {
    await open(tester, const DashboardScreen());
    await rounds(tester, 2);
    expect(ping.rounds, greaterThanOrEqualTo(2));

    lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
    await rounds(tester, 1);
    final before = (wifi.readings, ping.rounds);
    await rounds(tester, 5);
    expect((wifi.readings, ping.rounds), before);

    lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await rounds(tester, 2);
    expect(ping.rounds, greaterThan(before.$2));
    expect(find.text('LATENCY'), findsOneWidget);
    await close(tester);
  });

  testWidgets('nothing else measures during a survey', (tester) async {
    await open(tester, const DashboardScreen());
    await rounds(tester, 1);
    survey.startRecording();
    await rounds(tester, 1);
    expect(survey.state.phase, RecordingPhase.recording);
    final before = ping.rounds;
    await rounds(tester, 5);
    expect(ping.rounds, before);

    survey.discard();
    await rounds(tester, 2);
    expect(ping.rounds, greaterThan(before));
    await close(tester);
  });

  testWidgets('a round takes 3 seconds', (tester) async {
    await open(tester, const DashboardScreen());
    final before = ping.rounds;
    await rounds(tester, 10);
    expect(ping.rounds - before, 10);
    await close(tester);
  });

  testWidgets('the dashboard of a good connection', (tester) async {
    await open(tester, const DashboardScreen());
    await rounds(tester, 12);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('0 %', findRichText: true), findsOneWidget);
    await saveScreen(tester, 'dashboard');
    await close(tester);
  });

  testWidgets('a WiFi without internet is still a WiFi', (tester) async {
    wifi.info = _home.copyWith(hasInternet: false, inUse: false);
    await open(tester, const DashboardScreen());
    await rounds(tester, 4);
    expect(find.text('This WiFi has no internet'), findsOneWidget);
    expect(find.text('No WiFi Connection'), findsNothing);
    expect(find.text('-54'), findsOneWidget);
    expect(find.text('-- ms', findRichText: true), findsNWidgets(2));
    expect(ping.rounds, 0);
    await saveScreen(tester, 'dashboard_no_internet');
    await close(tester);
  });

  testWidgets('no answer is not a green value', (tester) async {
    ping.answers = false;
    wifi.info = _home.copyWith(rssi: -84);
    await open(tester, const DashboardScreen());
    await rounds(tester, 4);
    expect(find.text('-- ms', findRichText: true), findsNWidgets(2));
    expect(find.text('100 %', findRichText: true), findsOneWidget);
    expect(find.text('VERY WEAK'), findsOneWidget);
    await saveScreen(tester, 'dashboard_no_answer');
    await close(tester);
  });

  testWidgets('without WiFi the dashboard says so', (tester) async {
    wifi.info = null;
    await open(tester, const DashboardScreen());
    await rounds(tester, 2);
    expect(find.text('No WiFi Connection'), findsOneWidget);
    expect(ping.rounds, 0);
    await close(tester);
  });

  testWidgets('diagnostics show what is known and what is not',
      (tester) async {
    locationProblem = LocationProblem.notAllowed;
    wifi
      ..info = _home.copyWith(
          ssid: WifiInfoService.unknownSsid, security: null)
      ..nearby = null;
    await open(tester, const DiagnosticsScreen());
    await rounds(tester, 4);
    expect(find.text('The network name is hidden'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);
    expect(find.text('Hidden'), findsOneWidget);
    expect(find.text('0 networks'), findsNothing);
    await saveScreen(tester, 'diagnostics_hidden_name');
    await close(tester);
  });

  testWidgets('DNS shows failures and can be measured again',
      (tester) async {
    await open(tester, const DiagnosticsScreen());
    await rounds(tester, 4);
    await tester.scrollUntilVisible(find.text('failed'), 200);
    expect(find.text('12ms'), findsOneWidget);
    expect(dns.rounds, 1);
    await saveScreen(tester, 'diagnostics');
    await tester.tap(find.byTooltip('Measure again'));
    await tester.pump();
    await tester.pump();
    expect(dns.rounds, 2);
    await close(tester);
  });
}
