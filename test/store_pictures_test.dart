import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wifi_measure/app.dart';
import 'package:wifi_measure/core/theme/app_theme.dart';
import 'package:wifi_measure/data/models/ping_result.dart';
import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/data/services/dns_service.dart';
import 'package:wifi_measure/data/services/ping_service.dart';
import 'package:wifi_measure/data/services/service_providers.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/features/diagnostics/presentation/diagnostics_screen.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/router_spot.dart';
import 'package:wifi_measure/features/heatmap/presentation/map_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/rooms_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/survey_screen.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

import 'heatmap/home_on_screen.dart';
import 'heatmap/survey_fakes.dart';
import 'pictures.dart';

/// The pictures for the store pages, with a made-up home and network.
/// They end up in build/screens, like store_phone_map.png.

const _devices = [
  ('phone', Size(1080, 2340), 3.0),
  ('tablet7', Size(1200, 2048), 2.0),
  ('tablet10', Size(1920, 1200), 1.5),
];

class _Wifi extends WifiInfoService {
  int _reading = 0;

  @override
  Future<WifiInfo?> getCurrentWifiInfo() async => WifiInfo(
        ssid: 'Home WiFi',
        bssid: '02:00:5e:10:20:30',
        rssi: const [-47, -46, -48, -47, -49][_reading++ % 5],
        frequency: 5180,
        channel: 36,
        linkSpeed: 866,
        txLinkSpeed: 866,
        rxLinkSpeed: 780,
        maxTxLinkSpeed: 1200,
        maxRxLinkSpeed: 1200,
        security: 'WPA3',
        wifiStandard: 'WiFi 6 (802.11ax)',
        ipAddress: '192.168.1.20',
      );

  @override
  Future<int?> getChannelCongestion() async => 2;
}

class _Ping extends PingService {
  int _round = 0;

  @override
  Future<PingResult> measureLatency(
          {String host = '8.8.8.8', int count = 5}) async =>
      PingResult(
        averageLatency:
            const [14.0, 13.0, 14.0, 15.0, 14.0, 13.0, 16.0][_round++ % 7],
        jitter: const [2.1, 1.8, 2.4][_round % 3],
        sent: count,
        received: count,
      );
}

class _Dns extends DnsService {
  @override
  Future<List<DnsResult>> measureMultipleDns() async => const [
        DnsResult(hostname: 'google.com', resolutionTimeMs: 14),
        DnsResult(hostname: 'cloudflare.com', resolutionTimeMs: 11),
        DnsResult(hostname: 'amazon.com', resolutionTimeMs: 19),
      ];
}

/// Router in the corner of the living room.
const _corner = [
  (0, 1.9, 1.9, -41),
  (0, 3.9, 1.0, -50),
  (0, 1.2, 4.9, -56),
  (0, 3.7, 6.2, -66),
  (0, 6.9, 1.2, -63),
  (0, 7.0, 4.0, -73),
  (0, 7.2, 6.6, -84),
  (1, 2.4, 1.8, -62),
  (1, 7.0, 2.2, -79),
];

/// Router in the hall.
const _hall = [
  (0, 1.9, 1.9, -56),
  (0, 3.9, 1.0, -53),
  (0, 1.2, 4.9, -47),
  (0, 3.7, 6.2, -39),
  (0, 6.9, 1.2, -60),
  (0, 7.0, 4.0, -52),
  (0, 7.2, 6.6, -51),
  (1, 2.4, 1.8, -60),
  (1, 7.0, 2.2, -63),
];

void main() {
  late MemoryDatabase db;

  Future<void> addSurvey(String id, DateTime day, (double, double) router,
      Iterable<(int, double, double, int)> spots) async {
    await db.createSession(
        HeatmapSession(id: id, mapId: 'home', createdAt: day));
    await db.addRouter(
        RouterSpot(sessionId: id, floor: 0, x: router.$1, y: router.$2));
    for (final (floor, x, y, rssi) in spots) {
      await db.addPoint(HeatmapPoint(
        sessionId: id,
        floor: floor,
        x: x,
        y: y,
        rssi: rssi,
        ssid: 'Home WiFi',
        bssid: '02:00:5e:10:20:30',
        frequency: 5180,
        timestamp: day,
      ));
    }
  }

  setUpAll(loadFonts);
  setUp(() async {
    db = MemoryDatabase();
    await addHome(db, measured: false);
    await db.deleteSession('survey');
  });

  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds * 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  void pictureOn((String, Size, double) device, String name, Widget screen,
      Future<void> Function(WidgetTester tester)? steps) {
    final (deviceName, pixels, pixelRatio) = device;
    testWidgets('$name on $deviceName', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => <int, int>{},
      );
      useScreen(tester, pixels, pixelRatio);
      // Tests draw shadows as solid edges otherwise.
      debugDisableShadows = false;
      try {
        await tester.pumpWidget(photographed(ProviderScope(
          overrides: [
            wifiInfoServiceProvider.overrideWithValue(_Wifi()),
            pingServiceProvider.overrideWithValue(_Ping()),
            dnsServiceProvider.overrideWithValue(_Dns()),
            heatmapDatabaseProvider.overrideWithValue(db),
          ],
          child: screen is WifiMeasureApp
              ? screen
              : MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: appTheme(),
                  home: screen,
                ),
        )));
        await wait(tester, 2);
        await steps?.call(tester);
        // The colors are drawn outside the test's clock.
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 60)));
          await tester.pump();
        }
        await saveScreen(tester, 'store_${deviceName}_$name',
            pixelRatio: pixelRatio);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 8));
      } finally {
        debugDisableShadows = true;
      }
    });
  }

  void picture(String name, Widget screen,
      [Future<void> Function(WidgetTester tester)? steps]) {
    for (final device in _devices) {
      pictureOn(device, name, screen, steps);
    }
  }

  group('with a finished survey', () {
    setUp(() => addSurvey(
        'before', DateTime(2026, 12, 27, 18), (0.7, 0.7), _corner));

    picture('map', const SurveyScreen(mapId: 'home', sessionId: 'before'),
        (tester) async {
      await tester.tap(find.text('Show the result'));
      await wait(tester, 1);
    });
  });

  picture('dashboard', const WifiMeasureApp(), (t) => wait(t, 60));

  picture('explanation', const WifiMeasureApp(), (tester) async {
    await wait(tester, 61);
    await tester.tap(find.text('What does this mean?'));
    await wait(tester, 1);
  });

  group('in the middle of a survey', () {
    setUp(() => addSurvey('now', DateTime(2026, 12, 27, 18), (0.7, 0.7),
        _corner.take(3)));

    picture('measuring', const SurveyScreen(mapId: 'home', sessionId: 'now'),
        (tester) async {
      await tester.tapAt(on(tester, 6.9, 1.2));
      await wait(tester, 3);
    });
  });

  picture('rooms', const RoomsScreen(mapId: 'home'));

  group('with two surveys', () {
    setUp(() async {
      await addSurvey(
          'before', DateTime(2026, 12, 20, 18), (0.7, 0.7), _corner);
      await addSurvey('after', DateTime(2026, 12, 27, 18), (3.7, 6.8), _hall);
    });

    picture('surveys', const MapScreen(mapId: 'home'));
  });

  picture('diagnostics', const WifiMeasureApp(), (tester) async {
    await wait(tester, 20);
    await tester.tap(find.text('Diagnostics'));
    await wait(tester, 2);
  });
}
