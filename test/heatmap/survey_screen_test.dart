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
import 'package:wifi_measure/features/heatmap/data/models/wall_segment.dart';
import 'package:wifi_measure/features/heatmap/presentation/heatmap_tab.dart';
import 'package:wifi_measure/features/heatmap/presentation/survey_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/floor_painter.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/map_view.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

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

  /// Tap a place, stand there for 6 seconds.
  Future<void> measure(WidgetTester tester, double x, double y) async {
    await tester.tapAt(on(tester, x, y));
    await tester.pump(const Duration(seconds: 7));
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await settle(tester);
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
      expect(find.text('Draw the next room'), findsOneWidget);
      await saveScreen(tester, 'survey_3_named');

      await tapText(tester, 'Start measuring');
      expect(find.text('Room 1 of 1'), findsOneWidget);
      expect(find.textContaining('Stand anywhere in this room'),
          findsOneWidget);
      wifi.rssi = -47;
      await tester.tapAt(on(tester, 3, 4));
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('Stay where you are'), findsOneWidget);
      await saveScreen(tester, 'survey_4_measuring');
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.textContaining('-47 dBm, excellent.'), findsOneWidget);
      final point = db.points.single;
      expect(point.rssi, -47);
      expect((Offset(point.x, point.y) - const Offset(3, 4)).distance,
          lessThan(0.05));

      await tapText(tester, 'Show the result');
      expect(find.text('Weakest place: Living room, -47 dBm.'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(find.textContaining('1 floor, 1 room measured'), findsOneWidget);
    });

    testWidgets('the plan makes space for a room at its edge', (tester) async {
      await addHome(measured: false);
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tapText(tester, 'Draw rooms');
      final before = view(tester);
      await drag(tester, on(tester, 9, 8), on(tester, 10.9, 10));
      expect(db.rooms, hasLength(_boxes.length + 1));
      await tapText(tester, 'Office');
      expect(view(tester).scale, lessThan(before.scale));
      expect(find.text('Draw the next room'), findsOneWidget);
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
    testWidgets('the colors of a flat, pale where nothing was measured',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      expect(painter(tester).colors, isNotNull);
      expect(painter(tester).colorsOnlyInRooms, isTrue);
      expect(painter(tester).marked.single.name, 'Bedroom');
      expect(find.text('Bedroom'), findsOneWidget);
      expect(find.text('Room 5 of 5'), findsOneWidget);
      await saveScreen(tester, 'survey_6_flat');
    });

    testWidgets('one stays in a room and measures as often as one likes',
        (tester) async {
      await addHome(measured: false);
      await show(tester, const SurveyScreen(sessionId: 'home'));
      // Nothing measured yet: the button is there, but only skips the room.
      expect(find.text('Living room'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Next room: Kitchen'),
          findsOneWidget);
      await saveScreen(tester, 'survey_7_room');

      wifi.rssi = -42;
      await measure(tester, 1, 1);
      expect(find.text('Living room'), findsOneWidget);
      expect(find.textContaining('best where it is still pale'),
          findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Next room: Kitchen'),
          findsOneWidget);
      await saveScreen(tester, 'survey_8_one_place');

      wifi.rssi = -51;
      await measure(tester, 4, 1.5);
      await measure(tester, 1.2, 4.8);
      expect(find.text('Living room'), findsOneWidget);
      expect(find.textContaining('This room is covered'), findsOneWidget);
      expect(db.points, hasLength(3));
      await saveScreen(tester, 'survey_9_covered');

      await tapText(tester, 'Undo');
      expect(db.points, hasLength(2));
      expect(find.textContaining('-51 dBm'), findsOneWidget);
      await tapText(tester, 'Undo');
      expect(find.textContaining('-42 dBm'), findsOneWidget);
      await tapText(tester, 'Undo');
      expect(db.points, isEmpty);
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Living room'), findsOneWidget);
    });

    testWidgets('the button leads through all rooms and floors',
        (tester) async {
      await addHome(measured: false);
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await measure(tester, 1, 1);
      await tapText(tester, 'Next room: Kitchen');
      expect(find.text('Room 2 of 5'), findsOneWidget);
      // Another room than the one that was asked for is fine.
      await measure(tester, 4, 6);
      expect(find.text('Hall'), findsOneWidget);
      await tapText(tester, 'Next room: Bathroom');
      await measure(tester, 7, 4);
      await tapText(tester, 'Next room: Bedroom');
      wifi.rssi = -77;
      await measure(tester, 7, 7);
      await saveScreen(tester, 'survey_10_bedroom');
      // Back to the one that was passed over.
      await tapText(tester, 'Next room: Kitchen');
      await tapText(tester, 'Next floor: 1st floor');
      expect(find.text('Floor 2 of 2'), findsOneWidget);
      wifi.rssi = null;
      await measure(tester, 2, 2);
      expect(find.textContaining('No WiFi here.'), findsOneWidget);
      await tapText(tester, 'Next room: Bedroom 2');
      wifi.rssi = -70;
      await measure(tester, 7, 2);
      await tapText(tester, 'Show the result');
      expect(
          find.text('Weakest place: Office, 1st floor, no WiFi. '
              'Not measured: Kitchen.'),
          findsOneWidget);
      await saveScreen(tester, 'survey_11_result');

      // The one that was skipped is on the other floor.
      await tapText(tester, 'Measure more');
      expect(find.text('Floor 1 of 2'), findsOneWidget);
      expect(find.text('Kitchen'), findsOneWidget);
      await measure(tester, 7, 1.5);
      await tapText(tester, 'Show the result');
      expect(find.textContaining('Not measured'), findsNothing);
    });

    testWidgets('a finished survey opens with its result', (tester) async {
      await addHome();
      for (final (floor, x, y) in [(0, 7.0, 7.0), (1, 7.0, 2.0)]) {
        await db.addPoint(HeatmapPoint(
            sessionId: 'home',
            floor: floor,
            x: x,
            y: y,
            rssi: -79,
            ssid: '',
            bssid: '',
            frequency: 5180,
            timestamp: DateTime(2026)));
      }
      await show(tester, const SurveyScreen(sessionId: 'home'));
      expect(find.text('Your home is measured'), findsOneWidget);
      expect(painter(tester).marked, isEmpty);
      // Looking at the other floor does not change that.
      await tester.tap(find.byTooltip('Floor above'));
      await settle(tester);
      expect(find.text('Your home is measured'), findsOneWidget);
    });

    testWidgets('a reading can be looked at and deleted', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      final count = db.points.length;
      await tester.tapAt(on(tester, 3.8, 1.2) + const Offset(6, 6));
      await tester.pumpAndSettle();
      expect(find.textContaining('-60 dBm, good.'), findsOneWidget);
      expect(find.text('Living room'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      expect(wifi.readings, 0);

      await tapText(tester, 'Delete');
      expect(db.points, hasLength(count - 1));
    });

    testWidgets('a reading outside the rooms shows its colors there',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await measure(tester, 1, 7.5);
      expect(painter(tester).colorsOnlyInRooms, isFalse);
      expect(find.text('Outside the rooms'), findsOneWidget);
      await saveScreen(tester, 'survey_12_outside');
      await tapText(tester, 'Next room: Bedroom');
      expect(find.text('Room 5 of 5'), findsOneWidget);
    });

    testWidgets('a survey from before version 1.1 can be continued',
        (tester) async {
      await db.createSession(HeatmapSession(
          id: 'old', name: 'Old', createdAt: DateTime(2026, 3, 1)));
      db.walls.add(const WallSegment(
          sessionId: 'old', x1: 0, y1: 0, x2: 8, y2: 0));
      await db.addPoint(HeatmapPoint(
          sessionId: 'old',
          x: 2,
          y: 3,
          rssi: -55,
          ssid: '',
          bssid: '',
          frequency: 5180,
          timestamp: DateTime(2026)));
      await show(tester, const SurveyScreen(sessionId: 'old'));
      expect(find.text('This floor has no rooms yet'), findsOneWidget);
      await measure(tester, 6, 3);
      expect(db.points, hasLength(2));
      await tapText(tester, 'Undo');
      expect(db.points, hasLength(1));
      expect(find.widgetWithText(FilledButton, 'Draw rooms'), findsOneWidget);
    });

    testWidgets('without a plan, a tap measures nothing', (tester) async {
      await addHome();
      await db.saveFloor(SurveyFloor.named('home', 2));
      await show(tester, const SurveyScreen(sessionId: 'home'));
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Floor above'));
        await settle(tester);
      }
      await tester.tapAt(tester.getCenter(plan()));
      await tester.pump(const Duration(seconds: 7));
      expect(wifi.readings, 0);
      expect(find.text('This floor has no rooms yet'), findsOneWidget);
    });

    testWidgets('a hidden app stops measuring', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tester.tapAt(on(tester, 7, 7));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Stay where you are'), findsOneWidget);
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
      expect(find.textContaining('Stay where you are'), findsNothing);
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

    testWidgets('the plan does not jump while measuring', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      final size = tester.getSize(plan());
      final before = view(tester);
      await tester.tapAt(on(tester, 8.8, 7.8));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getSize(plan()), size);
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      expect(tester.getSize(plan()), size);
      expect(view(tester), before);
      await tapText(tester, 'Draw rooms');
      expect(tester.getSize(plan()), size);
    });
  });

  group('floors', () {
    testWidgets('arrows and swipes go up and down', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      expect(painter(tester).points, hasLength(7));
      expect(find.text('Floor 1 of 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Floor above'));
      await settle(tester);
      expect(find.text('Floor 2 of 2'), findsOneWidget);
      expect(painter(tester).points, hasLength(1));
      await saveScreen(tester, 'survey_13_upstairs');

      // On the plan.
      final center = tester.getCenter(plan());
      await drag(tester, center, center + const Offset(140, 10));
      expect(find.text('Floor 1 of 2'), findsOneWidget);
      // There is nothing below.
      await drag(tester, center, center + const Offset(140, 10));
      expect(find.text('Floor 1 of 2'), findsOneWidget);
      // Too short.
      await drag(tester, center, center - const Offset(50, 0));
      expect(find.text('Floor 1 of 2'), findsOneWidget);
      // On the bar, also while drawing.
      await tapText(tester, 'Draw rooms');
      await tester.fling(
          find.text('Ground floor'), const Offset(-120, 0), 800);
      await settle(tester);
      expect(find.text('Floor 2 of 2'), findsOneWidget);
      expect(db.rooms, hasLength(_boxes.length));
      expect(wifi.readings, 0);
    });

    testWidgets('zoomed in, a finger moves the plan instead', (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      final whole = view(tester);
      final center = tester.getCenter(plan());

      Future<void> pinch(double by) async {
        final one = await tester.startGesture(center - const Offset(90, 0));
        final two = await tester.startGesture(center + const Offset(90, 0));
        for (var i = 0; i < 10; i++) {
          await one.moveBy(Offset(-by, 0));
          await two.moveBy(Offset(by, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await one.up();
        await two.up();
        await tester.pumpAndSettle();
      }

      await pinch(7);
      final zoomed = view(tester);
      expect(zoomed.scale, greaterThan(whole.scale * 1.2));
      await drag(tester, center, center - const Offset(140, 0));
      expect(find.text('Floor 1 of 2'), findsOneWidget);
      expect(view(tester).origin.dx, lessThan(zoomed.origin.dx - 60));

      // Zoomed out again, the whole plan is back in the middle.
      await pinch(-8);
      expect(view(tester), whole);
    });

    testWidgets('with one floor there are no arrows', (tester) async {
      await db.createSession(HeatmapSession(
          id: 'flat', name: 'Flat', createdAt: DateTime(2026, 12, 21)));
      await show(tester, const SurveyScreen(sessionId: 'flat'));
      expect(find.byTooltip('Floor above'), findsNothing);
      expect(find.text('Tap to add a floor'), findsOneWidget);
    });

    testWidgets('the list shows, adds, renames and deletes them',
        (tester) async {
      await addHome();
      await show(tester, const SurveyScreen(sessionId: 'home'));
      await tapText(tester, 'Ground floor');
      expect(find.text('5 rooms, 4 measured'), findsOneWidget);
      expect(find.text('2 rooms, 1 measured'), findsOneWidget);
      await saveScreen(tester, 'survey_14_floors');
      await tapText(tester, '1st floor');
      expect(find.text('Floor 2 of 2'), findsOneWidget);

      await tapText(tester, '1st floor');
      await tapText(tester, 'Add floor below');
      expect(find.text('Basement'), findsOneWidget);
      expect(find.text('Floor 1 of 3'), findsOneWidget);
      expect(find.text('Draw your first room'), findsOneWidget);

      await tapText(tester, 'Basement');
      await tester.tap(find.byTooltip('Change Basement'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Rename');
      await tester.enterText(find.byType(TextField), 'Cellar');
      await tapText(tester, 'Save');
      expect(find.text('Cellar'), findsOneWidget);

      await tapText(tester, 'Cellar');
      await tester.tap(find.byTooltip('Change Cellar'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Delete');
      expect(find.textContaining('0 rooms and 0 measurements'), findsOneWidget);
      await tapText(tester, 'Delete');
      expect(find.text('Cellar'), findsNothing);
      expect(find.text('Floor 1 of 2'), findsOneWidget);
    });
  });

  testWidgets('the list of surveys renames and deletes', (tester) async {
    await addHome();
    await show(tester, const Scaffold(body: HeatmapTab()));
    expect(find.textContaining('2 floors, 5 of 7 rooms measured'),
        findsOneWidget);
    await saveScreen(tester, 'survey_15_list');

    await tester.tap(find.byTooltip('Change Home'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Rename');
    await tester.enterText(find.byType(TextField), 'Our house');
    await tapText(tester, 'Save');
    expect(find.text('Our house'), findsOneWidget);

    await tester.tap(find.byTooltip('Change Our house'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Delete');
    await tapText(tester, 'Delete');
    expect(db.sessions, isEmpty);
    expect(find.text('No surveys yet'), findsOneWidget);
  });
}
