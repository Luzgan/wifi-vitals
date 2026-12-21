import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:wifi_measure/core/theme/app_theme.dart';
import 'package:wifi_measure/data/models/ping_result.dart';
import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/data/services/dns_service.dart';
import 'package:wifi_measure/data/services/ping_service.dart';
import 'package:wifi_measure/data/services/service_providers.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/features/about/presentation/about_screen.dart';
import 'package:wifi_measure/features/dashboard/presentation/dashboard_screen.dart';
import 'package:wifi_measure/features/diagnostics/presentation/diagnostics_screen.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/presentation/heatmap_tab.dart';
import 'package:wifi_measure/features/heatmap/presentation/survey_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/floor_painter.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/name_dialogs.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

import 'heatmap/survey_fakes.dart';
import 'pictures.dart';

/// Every screen with too much of everything, on the phones where it is the
/// hardest. A text or a button that does not fit fails the test.

const _long = 'The very long name that somebody typed without thinking about '
    'the space on a phone';

const _phones = [
  ('small', Size(320, 568), 1.0),
  ('large_text', Size(360, 780), 2.0),
  ('small_large_text', Size(320, 568), 2.0),
  ('sideways', Size(780, 360), 1.0),
  ('sideways_large_text', Size(780, 360), 1.6),
  ('tablet', Size(800, 1280), 1.0),
];

class _LongWifi extends WifiInfoService {
  @override
  Future<WifiInfo?> getCurrentWifiInfo() async => const WifiInfo(
        // 32 characters, the most a network name can have.
        ssid: 'FRITZ!Box 7590 Wohnzimmer 5GHz!!',
        bssid: 'aa:bb:cc:dd:ee:ff',
        rssi: -100,
        frequency: 5885,
        channel: 177,
        linkSpeed: 11530,
        rxLinkSpeed: 11530,
        txLinkSpeed: 11530,
        security: 'WPA2/WPA3',
        wifiStandard: 'WiFi 6E (802.11ax)',
        ipAddress: '192.168.178.254',
        hasInternet: false,
      );
  @override
  Future<int?> getChannelCongestion() async => 128;
}

class _SlowPing extends PingService {
  @override
  Future<PingResult> measureLatency(
          {String host = '8.8.8.8', int count = 5}) async =>
      PingResult(
          averageLatency: 12873, jitter: 10432.7, sent: count, received: count);
}

class _SlowDns extends DnsService {
  @override
  Future<List<DnsResult>> measureMultipleDns() async => const [
        DnsResult(hostname: 'google.com', resolutionTimeMs: 4998),
        DnsResult(hostname: 'cloudflare.com', resolutionTimeMs: 1.2),
        DnsResult(hostname: 'amazon.com', resolutionTimeMs: null),
      ];
}

Room _room(String survey, int floor, String name, double left, double bottom,
        double width, double height) =>
    Room(
        sessionId: survey,
        floor: floor,
        name: name,
        left: left,
        bottom: bottom,
        width: width,
        height: height);

HeatmapPoint _point(String survey, double x, double y, int rssi) =>
    HeatmapPoint(
        sessionId: survey,
        x: x,
        y: y,
        rssi: rssi,
        ssid: '',
        bssid: '',
        frequency: 5180,
        timestamp: DateTime(2026));

/// 40 surveys. The first ones are extreme.
Future<MemoryDatabase> _surveys() async {
  final db = MemoryDatabase();
  for (var i = 0; i < 40; i++) {
    await db.createSession(HeatmapSession(
        id: '$i',
        name: i == 0 ? _long : 'Survey 12/${i + 1}',
        createdAt: DateTime(2026, 12, 21)));
  }

  // 9 floors, 30 rooms and 60 readings on one of them.
  for (var level = -2; level <= 6; level++) {
    await db.saveFloor(level == 0
        ? const SurveyFloor(sessionId: '0', level: 0, name: _long)
        : SurveyFloor.named('0', level));
  }
  for (var i = 0; i < 30; i++) {
    final name = i == 0
        ? _long
        : i == 4
            ? 'Conference room Kilimanjaro'
            : 'Office $i';
    await db.addRoom(
        _room('0', 0, name, (i % 6) * 2.5, (i ~/ 6) * 2.0, 2.5, 2));
  }
  for (var i = 0; i < 60; i++) {
    await db.addPoint(
        _point('0', 0.6 + (i % 10) * 0.9, 0.5 + (i ~/ 10) * 0.8, -35 - i));
  }

  // A building of 80 m, and a room that nobody gave a name.
  await db.addRoom(_room('1', 0, 'Corridor', 0, 0, 80, 2));
  await db.addRoom(_room('1', 0, '', 80, 0, 6, 6));

  // Everything measured, long names in the result.
  await db.saveFloor(
      const SurveyFloor(sessionId: '2', level: 0, name: _long));
  await db.saveFloor(SurveyFloor.named('2', 1));
  await db.addRoom(_room('2', 0, _long, 0, 0, 4, 4));
  await db.addPoint(_point('2', 2, 2, -83));

  // The next room has a long name.
  await db.addRoom(_room('3', 0, 'Hall', 0, 0, 4, 4));
  await db.addRoom(_room('3', 0, _long, 4, 0, 4, 4));
  return db;
}

void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'WiFi Vitals',
      packageName: 'app',
      version: '1.1.0',
      buildNumber: '4',
      buildSignature: '',
    );
    return loadFonts();
  });

  final plan = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is FloorPainter);

  for (final (phone, size, textScale) in _phones) {
    /// Show [screen], do something on it, and check that all buttons can be
    /// reached.
    void check(
      String name,
      Widget screen, {
      Future<void> Function(WidgetTester tester)? then,
    }) {
      testWidgets('$phone: $name', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = await _surveys();
        await tester.pumpWidget(photographed(ProviderScope(
          overrides: [
            wifiInfoServiceProvider.overrideWithValue(_LongWifi()),
            pingServiceProvider.overrideWithValue(_SlowPing()),
            dnsServiceProvider.overrideWithValue(_SlowDns()),
            heatmapDatabaseProvider.overrideWithValue(db),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(),
            home: screen,
          ),
        )));

        Future<void> settle() async {
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(seconds: 1));
          }
          // The colors are drawn outside the test's clock.
          for (var i = 0; i < 3; i++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump();
          }
        }

        await settle();
        if (then != null) {
          await then(tester);
          await settle();
        }
        await saveScreen(tester, 'x_${phone}_${name.replaceAll(' ', '_')}');

        // Buttons in the panel are never pushed off the screen. The names to
        // choose from can scroll.
        for (final type in [FilledButton, OutlinedButton]) {
          final buttons = find.byWidgetPredicate((w) => w.runtimeType == type);
          for (final button in buttons.evaluate()) {
            if (button.findAncestorWidgetOfExactType<RoomNameChips>() != null) {
              continue;
            }
            final box = button.renderObject! as RenderBox;
            final rect = box.localToGlobal(Offset.zero) & box.size;
            expect((Offset.zero & size).inflate(0.5).contains(rect.topLeft),
                isTrue,
                reason: '$rect');
            expect(
                (Offset.zero & size).inflate(0.5).contains(rect.bottomRight),
                isTrue,
                reason: '$rect');
          }
        }

        // The dots of an open room can be told apart. A corridor of 80 m is
        // the exception.
        final open = find.byWidgetPredicate((w) =>
            w is CustomPaint &&
            w.painter is FloorOverlayPainter &&
            (w.painter! as FloorOverlayPainter).room != null);
        if (open.evaluate().isNotEmpty) {
          final painter = tester.widget<CustomPaint>(open).painter!
              as FloorOverlayPainter;
          final room = roomRect(painter.view, painter.room!);
          expect(room.shortestSide, greaterThan(50), reason: '$room');
          expect((Offset.zero & tester.getSize(open)).contains(room.topLeft),
              isTrue);
          expect(
              (Offset.zero & tester.getSize(open)).contains(room.bottomRight),
              isTrue);
        }

        // End everything that measures.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 8));
      });
    }

    Widget tab(Widget child) => Scaffold(
        backgroundColor: const Color(0xFFF5F5F7), body: SafeArea(child: child));
    const house = SurveyScreen(sessionId: '0');

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> openFloors(WidgetTester tester) =>
        tap(tester, find.text(_long).last);

    check('dashboard', tab(const DashboardScreen()));
    check('dashboard further down', tab(const DashboardScreen()),
        then: (t) => t.drag(
            find.byType(SingleChildScrollView), const Offset(0, -2000)));
    check('explanation', tab(const DashboardScreen()), then: (t) async {
      await t.ensureVisible(find.text('LATENCY'));
      await tap(t, find.text('LATENCY'));
    });
    check('diagnostics', tab(const DiagnosticsScreen()));
    check('diagnostics further down', tab(const DiagnosticsScreen()),
        then: (t) => t.drag(find.byType(ListView), const Offset(0, -2000)));
    check('list', tab(const HeatmapTab()));
    check('about', tab(const AboutScreen()));

    check('house', house);
    check('house reading', house, then: (t) => t.tapAt(t.getCenter(plan)));
    Future<void> openRooms(WidgetTester tester) =>
        tap(tester, find.text('Rooms'));
    check('house rooms', house, then: openRooms);
    check('house room', house, then: (t) async {
      await openRooms(t);
      await t.tapAt(t.getCenter(plan));
    });
    check('house new room', house, then: (t) async {
      await openRooms(t);
      await tap(t, find.text('Add room'));
    });
    check('long neighbor', const SurveyScreen(sessionId: '3'), then: (t) async {
      await openRooms(t);
      await tap(t, find.text('Add room'));
    });
    check('building rooms', const SurveyScreen(sessionId: '1'), then: openRooms);
    check('empty new room', const SurveyScreen(sessionId: '5'),
        then: (t) => tap(t, find.text('Add room')));
    check('house floors', house, then: openFloors);
    check('house floor menu', house, then: (t) async {
      await openFloors(t);
      await tap(t, find.byTooltip('Change $_long'));
    });
    check('house delete floor', house, then: (t) async {
      await openFloors(t);
      await tap(t, find.byTooltip('Change $_long'));
      await tap(t, find.text('Delete'));
    });
    check('building', const SurveyScreen(sessionId: '1'));
    check('building measuring', const SurveyScreen(sessionId: '1'),
        then: (t) => t.tapAt(t.getCenter(plan)));
    check('building without name', const SurveyScreen(sessionId: '1'),
        then: (t) => tap(t, find.text('Next room')));
    check('result', const SurveyScreen(sessionId: '2'));
    check('long next room', const SurveyScreen(sessionId: '3'),
        then: (t) => t.tapAt(t.getCenter(plan) - Offset(t.getSize(plan).height / 8, 0)));
    check('empty', const SurveyScreen(sessionId: '5'));
  }
}
