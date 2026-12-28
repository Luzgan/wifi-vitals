import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_map.dart';
import 'package:wifi_measure/features/heatmap/data/models/wall_segment.dart';
import 'package:wifi_measure/features/heatmap/presentation/rooms_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/survey_screen.dart';

import '../pictures.dart';
import 'home_on_screen.dart';
import 'survey_fakes.dart';

void main() {
  late MemoryDatabase db;
  late FakeWifi wifi;

  setUpAll(loadFonts);
  setUp(() {
    db = MemoryDatabase();
    wifi = FakeWifi();
  });

  Future<void> show(WidgetTester tester, Widget screen) =>
      showOnPhone(tester, screen, db: db, wifi: wifi);

  Future<void> showSurvey(WidgetTester tester, {bool viewing = false}) => show(
      tester,
      SurveyScreen(mapId: 'home', sessionId: 'survey', viewing: viewing));

  Future<void> showRooms(WidgetTester tester) =>
      show(tester, const RoomsScreen(mapId: 'home'));

  group('rooms', () {
    testWidgets('a whole home with nothing but the button', (tester) async {
      await db.createMap(SurveyMap(
          id: 'home', name: 'Flat', createdAt: DateTime(2026, 12, 21)));
      await showRooms(tester);
      for (final name in ['Living room', 'Kitchen', 'Bedroom', 'Bathroom',
        'Hall', 'Office']) {
        await tapText(tester, 'Add room');
        await tapText(tester, name);
        await tapText(tester, 'Done');
      }
      expect(db.rooms, hasLength(6));
      for (final (i, a) in db.rooms.indexed) {
        for (final b in db.rooms.skip(i + 1)) {
          // They touch at most, no room is on top of another one.
          final width =
              math.min(a.right, b.right) - math.max(a.left, b.left);
          final height =
              math.min(a.top, b.top) - math.max(a.bottom, b.bottom);
          expect(width > 0 && height > 0, isFalse,
              reason: '${a.name} and ${b.name}');
        }
        expect(db.rooms.any((b) => b.id != a.id && b.touches(a)), isTrue);
      }
    });

    testWidgets('a double tap adds only one room', (tester) async {
      await addHome(db, measured: false);
      await showRooms(tester);
      await tester.tap(find.text('Add room'));
      await tester.tap(find.text('Add room'));
      await settle(tester);
      expect(db.rooms, hasLength(homeBoxes.length + 1));
    });

    testWidgets('a new room can be removed again', (tester) async {
      await addHome(db, measured: false);
      await showRooms(tester);
      await saveScreen(tester, 'survey_6_rooms');
      await tapPlus(tester, 'Add a room above Bedroom');
      expect(db.rooms, hasLength(homeBoxes.length + 1));
      // Without a choice it still has a name.
      expect(db.rooms.last.name, 'Room 1');
      await tapText(tester, 'Remove');
      expect(db.rooms, hasLength(homeBoxes.length));
      expect(find.text('Add the next room'), findsOneWidget);
    });

    testWidgets('a part of a room, and a name of its own', (tester) async {
      await addHome(db, measured: false);
      await showRooms(tester);
      await tapPlus(tester, 'Add a room right of Kitchen');
      await tapText(tester, 'Part of Kitchen');
      expect(db.rooms.last.name, 'Kitchen');
      // A second kitchen would get a number.
      expect(find.text('Kitchen 2'), findsOneWidget);

      await tapText(tester, 'Other name');
      await tester.enterText(find.byType(TextField), 'Pantry');
      await tapText(tester, 'Save');
      expect(db.rooms.last.name, 'Pantry');
      expect(find.widgetWithText(OutlinedButton, 'Pantry'), findsOneWidget);
    });

    testWidgets('a room can be resized, moved, renamed and deleted',
        (tester) async {
      await addHome(db, measured: false);
      await showRooms(tester);
      Room bedroom() => db.rooms.firstWhere((r) => r.name == 'Bedroom');

      await tester.tapAt(on(tester, 7, 6.5));
      await settle(tester);
      expect(find.text('4 × 3 m'), findsOneWidget);
      expect(find.byTooltip('Add a room above Bedroom'), findsNothing);
      await saveScreen(tester, 'survey_7_change');

      // The size follows the finger, half a meter at a time.
      final finger = await tester.startGesture(on(tester, 9, 6.5));
      for (final x in [9.5, 10.5, 9.6]) {
        await finger.moveTo(on(tester, x, 6.5));
        await tester.pump();
      }
      expect(find.text('4.5 × 3 m'), findsOneWidget);
      await saveScreen(tester, 'survey_7_dragging');
      await finger.moveTo(on(tester, 9, 6.5));
      await finger.up();
      await settle(tester);
      expect((bedroom().left, bedroom().width), (5.0, 4.0));

      // The right wall, then the upper one.
      await drag(tester, on(tester, 9, 6.5), on(tester, 8, 6.5));
      expect((bedroom().left, bedroom().width), (5.0, 3.0));
      await drag(tester, on(tester, 6.5, 8), on(tester, 6.5, 9));
      expect((bedroom().bottom, bedroom().height), (5.0, 4.0));
      expect(find.text('3 × 4 m'), findsOneWidget);
      // The left wall cannot go past the right one.
      await drag(tester, on(tester, 5, 7), on(tester, 9, 7));
      expect((bedroom().left, bedroom().width), (7.0, 1.0));

      await drag(tester, on(tester, 7, 7), on(tester, 5, 7));
      await drag(tester, on(tester, 6.5, 7), on(tester, 7, 8));
      expect((bedroom().left, bedroom().bottom), (5.5, 6.0));

      await tapText(tester, 'Rename');
      await tapText(tester, 'Office');
      await tapText(tester, 'Done');
      expect(db.rooms.any((r) => r.name == 'Office' && r.floor == 0), isTrue);

      await tester.tapAt(on(tester, 7, 8));
      await settle(tester);
      await tapText(tester, 'Delete');
      expect(db.rooms, hasLength(homeBoxes.length - 1));
    });

    testWidgets('a tap next to a room closes it', (tester) async {
      await addHome(db, measured: false);
      await showRooms(tester);
      await tester.tapAt(on(tester, 7, 1.5));
      await settle(tester);
      expect(find.text('Rename'), findsOneWidget);
      await tester.tapAt(on(tester, 1, 7.6));
      await settle(tester);
      expect(find.text('Rename'), findsNothing);
      expect(db.rooms, hasLength(homeBoxes.length));
    });

    testWidgets('a finger on an empty place adds nothing', (tester) async {
      await addHome(db, measured: false);
      await showRooms(tester);
      await drag(tester, on(tester, 0.2, 7.8), on(tester, 1.8, 6.4));
      expect(db.rooms, hasLength(homeBoxes.length));
      expect(find.text('Floor 1 of 2'), findsOneWidget);
    });
  });

  group('measuring', () {
    testWidgets('the colors of a flat, pale where nothing was measured',
        (tester) async {
      await addHome(db);
      await showSurvey(tester);
      expect(painter(tester).colors, isNotNull);
      expect(painter(tester).colorsOnlyInRooms, isTrue);
      expect(painter(tester).marked.single.name, 'Bedroom');
      expect(find.text('Bedroom'), findsOneWidget);
      expect(find.text('Room 5 of 5'), findsOneWidget);
      await saveScreen(tester, 'survey_6_flat');
    });

    testWidgets('a good and a bad reading in one room', (tester) async {
      await addHome(db, measured: false);
      await showSurvey(tester);
      wifi.rssi = -42;
      await measure(tester, 1, 1.5);
      wifi.rssi = -80;
      await measure(tester, 4.2, 1.5);
      await saveScreen(tester, 'survey_8_good_and_bad');
    });

    testWidgets('one stays in a room and measures as often as one likes',
        (tester) async {
      await addHome(db, measured: false);
      await showSurvey(tester);
      // Nothing measured yet: the button is there, but only skips the room.
      expect(find.text('Living room'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Next room: Kitchen'),
          findsOneWidget);
      await saveScreen(tester, 'survey_7_room');

      wifi.rssi = -42;
      await measure(tester, 1, 1);
      expect(find.text('Living room'), findsOneWidget);
      expect(find.textContaining('still pale, or go on'),
          findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Next room: Kitchen'),
          findsOneWidget);
      await saveScreen(tester, 'survey_8_one_place');

      wifi.rssi = -51;
      await measure(tester, 4, 1.5);
      await measure(tester, 1.2, 4.8);
      expect(find.text('Living room'), findsOneWidget);
      expect(find.textContaining('covered this room'), findsOneWidget);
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
      await addHome(db, measured: false);
      await showSurvey(tester);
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
      expect(find.text('Weakest spot: Office'), findsOneWidget);
      expect(find.text('no WiFi'), findsOneWidget);
      expect(
          find.text('1st floor. 6 of 7 rooms measured. '
              'Still missing: Kitchen.'),
          findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Finish survey'),
          findsOneWidget);
      await saveScreen(tester, 'survey_11_result');

      // The one that was skipped is on the other floor.
      await tapText(tester, 'Measure more');
      expect(find.text('Floor 1 of 2'), findsOneWidget);
      expect(find.text('Kitchen'), findsOneWidget);
      await measure(tester, 7, 1.5);
      await tapText(tester, 'Show the result');
      expect(find.textContaining('Every room measured.'), findsOneWidget);
    });

    testWidgets('a survey can be looked at without measuring', (tester) async {
      await addHome(db);
      for (final (floor, x, y) in [(0, 7.0, 7.0), (1, 7.0, 2.0)]) {
        await db.addPoint(HeatmapPoint(
            sessionId: 'survey',
            floor: floor,
            x: x,
            y: y,
            rssi: -79,
            ssid: '',
            bssid: '',
            frequency: 5180,
            timestamp: DateTime(2026)));
      }
      await showSurvey(tester, viewing: true);
      expect(find.text('Survey of 21 Dec 2026'), findsOneWidget);
      expect(find.textContaining('Every room measured.'), findsOneWidget);
      expect(painter(tester).marked, isEmpty);
      await tester.tapAt(on(tester, 1, 3));
      await tester.pump(const Duration(seconds: 7));
      expect(wifi.readings, 0);
      // Looking at the other floor does not change that.
      await tester.tap(find.byTooltip('Floor above'));
      await settle(tester);
      expect(find.textContaining('Every room measured.'), findsOneWidget);
      await saveScreen(tester, 'survey_16_view');

      await tapText(tester, 'Measure more');
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Room 1 of 2'), findsOneWidget);
    });

    testWidgets('a reading can be looked at and deleted', (tester) async {
      await addHome(db);
      await showSurvey(tester);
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
      await addHome(db);
      await showSurvey(tester);
      await measure(tester, 1, 7.5);
      expect(painter(tester).colorsOnlyInRooms, isFalse);
      expect(find.text('Outside your rooms'), findsOneWidget);
      await saveScreen(tester, 'survey_12_outside');
      await tapText(tester, 'Next room: Bedroom');
      expect(find.text('Room 5 of 5'), findsOneWidget);
    });

    testWidgets('a survey from before version 1.1 can be continued',
        (tester) async {
      await db.createMap(SurveyMap(
          id: 'home', name: 'Old', createdAt: DateTime(2026, 3, 1)));
      await db.createSession(HeatmapSession(
          id: 'survey', mapId: 'home', createdAt: DateTime(2026, 3, 1)));
      db.walls.add(
          const WallSegment(mapId: 'home', x1: 0, y1: 0, x2: 8, y2: 0));
      await db.addPoint(HeatmapPoint(
          sessionId: 'survey',
          x: 2,
          y: 3,
          rssi: -55,
          ssid: '',
          bssid: '',
          frequency: 5180,
          timestamp: DateTime(2026)));
      await showSurvey(tester, viewing: true);
      expect(find.text('Weakest spot'), findsOneWidget);
      expect(find.text('-55 dBm'), findsOneWidget);
      expect(find.text('1 spot measured.'), findsOneWidget);
      await saveScreen(tester, 'survey_17_old');

      await tapText(tester, 'Measure more');
      expect(find.text('No rooms on this floor'), findsOneWidget);
      await measure(tester, 6, 3);
      expect(db.points, hasLength(2));
      await tapText(tester, 'Undo');
      expect(db.points, hasLength(1));
      await tapText(tester, 'Back to the map');
      expect(find.textContaining('You\'ve measured 1 spot.'), findsOneWidget);
    });

    testWidgets('without a plan, a tap measures nothing', (tester) async {
      await addHome(db);
      await db.saveFloor(SurveyFloor.named('home', 2));
      await showSurvey(tester);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Floor above'));
        await settle(tester);
      }
      await tester.tapAt(tester.getCenter(plan()));
      await tester.pump(const Duration(seconds: 7));
      expect(wifi.readings, 0);
      expect(find.text('No rooms on this floor'), findsOneWidget);
    });

    testWidgets('a hidden app stops measuring', (tester) async {
      await addHome(db);
      await showSurvey(tester);
      await tester.tapAt(on(tester, 7, 7));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Stay there.'), findsOneWidget);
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
      expect(find.textContaining('Stay there.'), findsNothing);
      expect(db.points, hasLength(homeSpots.length));
    });

    testWidgets('leaving while measuring is fine', (tester) async {
      await addHome(db);
      await showSurvey(tester);
      await tester.tapAt(on(tester, 7, 7));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      expect(db.points, hasLength(homeSpots.length));
    });

    testWidgets('a room that was skipped can be measured later',
        (tester) async {
      await addHome(db, measured: false);
      await showSurvey(tester);
      for (final name in ['Kitchen', 'Hall', 'Bathroom', 'Bedroom']) {
        await tapText(tester, 'Next room: $name');
      }
      await tapText(tester, 'Next floor: 1st floor');
      await tapText(tester, 'Next room: Bedroom 2');
      await tapText(tester, 'Show the result');
      expect(find.text('Nothing measured yet'), findsOneWidget);
      await tapText(tester, 'Measure more');
      expect(find.text('Room 1 of 2'), findsOneWidget);
    });

    testWidgets('the plan does not jump while measuring', (tester) async {
      await addHome(db);
      await showSurvey(tester);
      final size = tester.getSize(plan());
      final before = view(tester);
      await tester.tapAt(on(tester, 8.8, 7.8));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getSize(plan()), size);
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      expect(tester.getSize(plan()), size);
      expect(view(tester), before);
    });
  });

  group('floors', () {
    testWidgets('arrows and swipes go up and down', (tester) async {
      await addHome(db);
      await showSurvey(tester);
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
      // On the bar.
      await tester.fling(
          find.text('Ground floor'), const Offset(-120, 0), 800);
      await settle(tester);
      expect(find.text('Floor 2 of 2'), findsOneWidget);
      expect(db.rooms, hasLength(homeBoxes.length));
      expect(wifi.readings, 0);
    });

    /// Two fingers around the middle of the plan, [by] pixels a step apart.
    Future<void> pinch(WidgetTester tester, double by) async {
      final center = tester.getCenter(plan());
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

    testWidgets('zoomed in, a finger moves the plan instead', (tester) async {
      await addHome(db);
      await showSurvey(tester);
      final whole = view(tester);
      final center = tester.getCenter(plan());
      await pinch(tester, 7);
      final zoomed = view(tester);
      expect(zoomed.scale, greaterThan(whole.scale * 1.2));
      await drag(tester, center, center - const Offset(140, 0));
      expect(find.text('Floor 1 of 2'), findsOneWidget);
      expect(view(tester).origin.dx, lessThan(zoomed.origin.dx - 60));
    });

    testWidgets('zoomed out, it stays that small', (tester) async {
      await addHome(db);
      await showSurvey(tester);
      final whole = view(tester).scale;
      await pinch(tester, -3);
      final small = view(tester).scale;
      expect(small, lessThan(whole * 0.9));
      await pinch(tester, -8);
      expect(view(tester).scale, lessThan(small));
      expect(view(tester).scale, closeTo(whole * 0.35, 0.01));
      // All of it is visible, so a swipe still changes the floor.
      final center = tester.getCenter(plan());
      await drag(tester, center, center - const Offset(140, 0));
      expect(find.text('Floor 2 of 2'), findsOneWidget);
    });

    testWidgets('zoomed out, there is space to make a room larger',
        (tester) async {
      await addHome(db, measured: false);
      await showRooms(tester);
      await pinch(tester, -4);
      final small = view(tester).scale;
      // Neither opening a room nor adding one changes the size again.
      await tester.tapAt(on(tester, 7, 6.5));
      await settle(tester);
      expect(view(tester).scale, small);
      await drag(tester, on(tester, 9, 6.5), on(tester, 13, 6.5));
      expect(db.rooms.firstWhere((r) => r.name == 'Bedroom').width, 8);
      await tapText(tester, 'Done');
      await tapText(tester, 'Add room');
      expect(view(tester).scale, small);

      // The plan can be moved, but not out of sight.
      await tapText(tester, 'Done');
      final corner = tester.getTopLeft(plan()) + const Offset(20, 20);
      for (var i = 0; i < 4; i++) {
        await drag(tester, corner, corner + const Offset(300, 0));
      }
      final left = view(tester).toCanvas(0, 0).dx;
      expect(left, greaterThan(0));
      expect(left, lessThan(tester.getSize(plan()).width));
    });

    testWidgets('with one floor there are no arrows', (tester) async {
      await db.createMap(SurveyMap(
          id: 'home', name: 'Flat', createdAt: DateTime(2026, 12, 21)));
      await showRooms(tester);
      expect(find.byTooltip('Floor above'), findsNothing);
      expect(find.text('Tap to add a floor'), findsOneWidget);
    });

    testWidgets('a survey only goes through them', (tester) async {
      await addHome(db);
      await showSurvey(tester);
      await tapText(tester, 'Ground floor');
      expect(find.text('5 rooms, 4 measured'), findsOneWidget);
      expect(find.text('2 rooms, 1 measured'), findsOneWidget);
      expect(find.text('Add floor above'), findsNothing);
      expect(find.byTooltip('Change 1st floor'), findsNothing);
      await saveScreen(tester, 'survey_14_floors');
      await tapText(tester, '1st floor');
      expect(find.text('Floor 2 of 2'), findsOneWidget);
    });

    testWidgets('the list shows, adds, renames and deletes them',
        (tester) async {
      await addHome(db);
      await showRooms(tester);
      await tapText(tester, 'Ground floor');
      expect(find.text('5 rooms'), findsOneWidget);
      expect(find.text('2 rooms'), findsOneWidget);
      await saveScreen(tester, 'rooms_floors');
      await tapText(tester, '1st floor');
      expect(find.text('Floor 2 of 2'), findsOneWidget);

      await tapText(tester, '1st floor');
      await tapText(tester, 'Add floor below');
      expect(find.text('Basement'), findsOneWidget);
      expect(find.text('Floor 1 of 3'), findsOneWidget);
      expect(find.text('Add your first room'), findsNWidgets(2));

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
      expect(find.text('It has no rooms yet.'), findsOneWidget);
      await tapText(tester, 'Delete');
      expect(find.text('Cellar'), findsNothing);
      expect(find.text('Floor 1 of 2'), findsOneWidget);

      await tapText(tester, 'Ground floor');
      await tester.tap(find.byTooltip('Change 1st floor'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Delete');
      expect(
          find.text('Its 2 rooms and everything measured there will be gone.'),
          findsOneWidget);
      await saveScreen(tester, 'rooms_delete_floor');
    });
  });
}
