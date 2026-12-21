import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wifi_measure/core/theme/app_theme.dart';
import 'package:wifi_measure/data/services/service_providers.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/presentation/heatmap_tab.dart';
import 'package:wifi_measure/features/heatmap/presentation/survey_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/floor_painter.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/map_view.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/survey_image.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';
import 'package:wifi_measure/features/heatmap/providers/survey_controller.dart';

import '../pictures.dart';
import 'survey_fakes.dart';

/// A flat of 9 x 8 m with an L-shaped living room, and a bedroom upstairs.
const _boxes = [
  ('Living room', 0, 0.0, 0.0, 5.0, 4.0),
  ('Living room', 0, 0.0, 4.0, 2.5, 2.0),
  ('Kitchen', 0, 5.0, 0.0, 4.0, 3.0),
  ('Hall', 0, 2.5, 4.0, 2.5, 4.0),
  ('Bathroom', 0, 5.0, 3.0, 4.0, 2.0),
  ('Bedroom', 0, 5.0, 5.0, 4.0, 3.0),
  ('Office', 1, 0.0, 0.0, 5.0, 4.0),
  ('Bedroom 2', 1, 5.0, 0.0, 4.0, 4.0),
];

/// Measured places. The router is in the lower left corner.
const _spots = [
  (0, 1.0, 1.0),
  (0, 3.8, 1.2),
  (0, 1.2, 4.8),
  (0, 3.0, 2.8),
  (0, 6.8, 1.4),
  (0, 3.7, 6.0),
  (0, 7.0, 4.0),
  (1, 2.0, 2.0),
];

void main() {
  late MemoryDatabase db;
  late FakeWifi wifi;

  setUpAll(loadFonts);
  setUp(() {
    db = MemoryDatabase();
    wifi = FakeWifi();
  });

  Future<void> addHome({bool measured = true}) async {
    await db.createSession(HeatmapSession(
        id: 'home', name: 'Home', createdAt: DateTime(2026, 12, 21, 14)));
    for (final (name, floor, left, bottom, width, height) in _boxes) {
      await db.addRoom(Room(
        sessionId: 'home',
        floor: floor,
        name: name,
        left: left,
        bottom: bottom,
        width: width,
        height: height,
      ));
    }
    await db.saveFloor(SurveyFloor.named('home', 1));
    if (!measured) return;
    for (final (floor, x, y) in _spots) {
      final rssi =
          (-38 - math.sqrt(x * x + y * y) * 5.5 - floor * 14).round();
      await db.addPoint(rssi < -84
          ? HeatmapPoint.noConnection(
              sessionId: 'home',
              floor: floor,
              x: x,
              y: y,
              timestamp: DateTime(2026))
          : HeatmapPoint(
              sessionId: 'home',
              floor: floor,
              x: x,
              y: y,
              rssi: rssi,
              ssid: 'Home',
              bssid: 'aa',
              frequency: 5180,
              timestamp: DateTime(2026)));
    }
  }

  /// Let the colors be drawn, which happens outside the test's clock.
  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, Widget screen) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(photographed(ProviderScope(
      overrides: [
        heatmapDatabaseProvider.overrideWithValue(db),
        wifiInfoServiceProvider.overrideWithValue(wifi),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: screen,
      ),
    )));
    await settle(tester);
  }

  Finder plan() => find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is FloorPainter);
  FloorPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(plan()).painter! as FloorPainter;
  MapView view(WidgetTester tester) => painter(tester).view;

  /// Where a place on the plan is on the screen.
  Offset on(WidgetTester tester, double x, double y) =>
      tester.getTopLeft(plan()) + view(tester).toCanvas(x, y);

  Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
    final finger = await tester.startGesture(from);
    for (var i = 1; i <= 10; i++) {
      await finger.moveTo(Offset.lerp(from, to, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
  }

  group('drawing', () {
    testWidgets('a new survey: draw a room, name it, measure it',
        (tester) async {
      await show(tester, const Scaffold(body: HeatmapTab()));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await settle(tester);
      expect(find.text('Draw your first room'), findsOneWidget);
      await saveScreen(tester, 'survey_1_empty');

      // A finger that is not exact: 1.1 to 5.2 m, 2.1 to 5.9 m.
      final from = on(tester, 1.1, 5.9), to = on(tester, 5.2, 2.1);
      final finger = await tester.startGesture(from);
      for (var i = 1; i <= 10; i++) {
        await finger.moveTo(Offset.lerp(from, to, i / 10)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await saveScreen(tester, 'survey_2_drawing');
      await finger.up();
      await tester.pumpAndSettle();
      final room = db.rooms.single;
      expect((room.left, room.bottom, room.width, room.height),
          (1.0, 2.0, 4.0, 4.0));

      expect(find.text('Which room is it?'), findsOneWidget);
      await saveScreen(tester, 'survey_3_name');
      await tester.tap(find.text('Living room'));
      await tester.pumpAndSettle();
      expect(db.rooms.single.name, 'Living room');
      expect(find.text('Drag to draw the next room'), findsOneWidget);

      await tester.tap(find.text('Measure'));
      await tester.pumpAndSettle();
      expect(find.text('Tap where you stand'), findsOneWidget);
      wifi.rssi = -47;
      await tester.tapAt(on(tester, 3, 4));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Stay on this spot'), findsOneWidget);
      await saveScreen(tester, 'survey_4_measuring');
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text('-47 dBm'), findsOneWidget);
      final point = db.points.single;
      expect(point.rssi, -47);
      expect((Offset(point.x, point.y) - const Offset(3, 4)).distance,
          lessThan(0.05));

      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(find.textContaining('1 measurement'), findsOneWidget);
    });

    testWidgets('a survey that stayed empty is not kept', (tester) async {
      await show(tester, const Scaffold(body: HeatmapTab()));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await settle(tester);
      expect(db.sessions, hasLength(1));
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(db.sessions, isEmpty);
      expect(find.text('No surveys yet'), findsOneWidget);
    });

    testWidgets('a tiny drag draws nothing', (tester) async {
      await addHome(measured: false);
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tap(find.text('Draw rooms'));
      await tester.pumpAndSettle();
      await drag(tester, on(tester, 0.5, 7.5), on(tester, 2, 7.4));
      expect(db.rooms, hasLength(_boxes.length));
    });

    testWidgets('a room can be moved, resized and deleted', (tester) async {
      await addHome(measured: false);
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tap(find.text('Draw rooms'));
      await tester.pumpAndSettle();
      Room bedroom() => db.rooms.firstWhere((r) => r.name == 'Bedroom');

      await tester.tapAt(on(tester, 7, 6.5));
      await tester.pumpAndSettle();
      expect(find.text('4 × 3 m'), findsOneWidget);
      await saveScreen(tester, 'survey_5_selected');

      await drag(tester, on(tester, 7, 6.5), on(tester, 6.5, 7.5));
      expect((bedroom().left, bedroom().bottom), (4.5, 6.0));

      // The upper right corner.
      await drag(tester, on(tester, 8.5, 9), on(tester, 8, 8));
      expect((bedroom().width, bedroom().height), (3.5, 2.0));
      expect((bedroom().left, bedroom().bottom), (4.5, 6.0));

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(db.rooms.where((r) => r.name == 'Bedroom'), isEmpty);
    });

    testWidgets('two fingers zoom and do not draw', (tester) async {
      await addHome(measured: false);
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tap(find.text('Draw rooms'));
      await tester.pumpAndSettle();
      final before = view(tester).scale;
      final center = tester.getCenter(plan());

      final one = await tester.startGesture(center - const Offset(40, 0));
      await one.moveBy(const Offset(-30, -40));
      await tester.pump();
      final two = await tester.startGesture(center + const Offset(40, 0));
      for (var i = 0; i < 8; i++) {
        await one.moveBy(const Offset(-6, 0));
        await two.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await one.up();
      await two.up();
      await tester.pumpAndSettle();
      expect(view(tester).scale, greaterThan(before * 1.2));
      expect(db.rooms, hasLength(_boxes.length));
    });
  });

  group('measuring', () {
    testWidgets('the colors of a flat, faded where nothing was measured',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      expect(painter(tester).colors, isNotNull);
      expect(painter(tester).colorsOnlyInRooms, isTrue);
      expect(find.text('Not measured yet: Bedroom'), findsOneWidget);
      await saveScreen(tester, 'survey_6_flat');
    });

    testWidgets('a reading can be looked at, repeated and deleted',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      final count = db.points.length;
      await tester.tapAt(on(tester, 3.8, 1.2) + const Offset(6, 6));
      await tester.pumpAndSettle();
      expect(find.text('-60 dBm'), findsOneWidget);
      await saveScreen(tester, 'survey_7_reading');

      wifi.rssi = -66;
      await tester.tap(find.text('Measure again'));
      await tester.pump(const Duration(seconds: 7));
      await settle(tester);
      expect(find.text('-66 dBm'), findsOneWidget);
      expect(db.points, hasLength(count));

      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(db.points, hasLength(count - 1));
    });

    testWidgets('dragging moves the plan and measures nothing',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      final before = view(tester).origin;
      final center = tester.getCenter(plan());
      await drag(tester, center, center + const Offset(60, 40));
      final moved = view(tester).origin - before;
      expect(moved.dx, inInclusiveRange(20, 60));
      expect(moved.dy, inInclusiveRange(10, 40));
      expect(wifi.readings, 0);
      await tester.pump(const Duration(seconds: 7));
      expect(db.points, hasLength(_spots.length));

      await tester.tap(find.byTooltip('Show everything'));
      await tester.pumpAndSettle();
      expect(view(tester).origin, before);
    });

    testWidgets('a reading outside the rooms shows its colors there',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tapAt(on(tester, 1, 7.5));
      await tester.pump(const Duration(seconds: 7));
      await settle(tester);
      expect(painter(tester).colorsOnlyInRooms, isFalse);
      await saveScreen(tester, 'survey_10_outside');
    });

    testWidgets('a hidden app stops measuring', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tapAt(on(tester, 7, 7));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Stay on this spot'), findsOneWidget);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(seconds: 7));
      await settle(tester);
      expect(find.text('Stay on this spot'), findsNothing);
      expect(db.points, hasLength(_spots.length));
    });

    testWidgets('leaving while measuring is fine', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tapAt(on(tester, 7, 7));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      expect(db.points, hasLength(_spots.length));
    });

    testWidgets('the map keeps its size whatever the panel shows',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      final size = tester.getSize(plan());
      await tester.tapAt(on(tester, 1, 1));
      await tester.pumpAndSettle();
      expect(tester.getSize(plan()), size);
      await tester.tap(find.text('Draw rooms'));
      await tester.pumpAndSettle();
      expect(tester.getSize(plan()), size);
    });
  });

  group('floors', () {
    testWidgets('each has its own rooms and readings', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      expect(painter(tester).points, hasLength(7));
      await tester.tap(find.text('1st floor'));
      await settle(tester);
      expect(painter(tester).points, hasLength(1));
      expect(find.text('Not measured yet: Bedroom 2'), findsOneWidget);
      await saveScreen(tester, 'survey_8_upstairs');
    });

    testWidgets('one more can be added, renamed and deleted', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tap(find.text('Add floor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Below'));
      await settle(tester);
      expect(find.text('Basement'), findsOneWidget);
      expect(find.text('Draw your first room'), findsOneWidget);

      await tester.tap(find.text('Basement'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Cellar');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Cellar'), findsOneWidget);

      await tester.tap(find.text('Cellar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0 rooms and 0 measurements'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(find.text('Cellar'), findsNothing);
      expect(painter(tester).points, hasLength(7));
    });
  });

  group('shared picture', () {
    testWidgets('has every floor, a scale and a legend', (tester) async {
      await addHome();
      await tester.runAsync(() async {
        final survey = SurveyController(id: 'home', db: db, wifi: wifi);
        while (survey.state.loading) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final image = await renderSurveyImage(survey.state);
        expect(image.width, 1200);
        expect(image.height, greaterThan(1500));
        // White in the corner, so it can be read on a dark screen.
        expect((await image.toByteData())!.getUint32(0), 0xFFFFFFFF);
        await savePicture(image, 'survey_9_shared');
        image.dispose();
        survey.dispose();
      });
    });

    test('the scale bar has a round length that fits', () {
      expect(scaleBarMeters(20, 360), 2);
      expect(scaleBarMeters(5, 360), 10);
      expect(scaleBarMeters(300, 360), 0.5);
    });
  });
}
