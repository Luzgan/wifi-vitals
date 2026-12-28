import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_map.dart';
import 'package:wifi_measure/features/heatmap/data/models/wall_segment.dart';
import 'package:wifi_measure/features/heatmap/presentation/map_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/maps_tab.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/map_dialogs.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/plan_picture.dart';

import '../pictures.dart';
import 'home_on_screen.dart';
import 'survey_fakes.dart';

HeatmapPoint _reading(String survey, double x, double y,
        {int floor = 0, int rssi = -60}) =>
    HeatmapPoint(
        sessionId: survey,
        floor: floor,
        x: x,
        y: y,
        rssi: rssi,
        ssid: '',
        bssid: '',
        frequency: 5180,
        timestamp: DateTime(2026));

/// Making maps, and starting surveys from them.
void main() {
  late MemoryDatabase db;
  late FakeWifi wifi;

  setUpAll(loadFonts);
  setUp(() {
    db = MemoryDatabase();
    wifi = FakeWifi();
  });

  Future<void> showMaps(WidgetTester tester) => showOnPhone(
      tester,
      const Scaffold(
          backgroundColor: Color(0xFFF5F5F7),
          body: SafeArea(child: MapsTab())),
      db: db,
      wifi: wifi);

  Future<void> showMap(WidgetTester tester) =>
      showOnPhone(tester, const MapScreen(mapId: 'home'), db: db, wifi: wifi);

  Future<void> goBack(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back').last);
    await settle(tester);
  }

  testWidgets('from no map at all to the first survey', (tester) async {
    await showMaps(tester);
    expect(find.text('Map your home'), findsOneWidget);
    await saveScreen(tester, 'maps_1_none');

    await tapText(tester, 'New map');
    expect(find.text('What should it be called?'), findsOneWidget);
    await saveScreen(tester, 'maps_2_new');
    await tapText(tester, 'Create map');
    expect(db.maps.values.single.name, 'Home');

    // Without a room there is nothing to save yet.
    expect(find.text('Add your first room'), findsNWidgets(2));
    expect(find.text('Save map'), findsNothing);
    await tapText(tester, 'Add room');
    await tapText(tester, 'Living room');
    await tapText(tester, 'Done');
    await tapPlus(tester, 'Add a room right of Living room');
    await tapText(tester, 'Kitchen');
    await tapText(tester, 'Done');
    await saveScreen(tester, 'maps_3_rooms');
    await tapText(tester, 'Save map');

    expect(find.text('Home is saved.'), findsOneWidget);
    expect(find.text('1 floor, 2 rooms'), findsOneWidget);
    expect(find.textContaining('None yet.'), findsOneWidget);
    await saveScreen(tester, 'maps_4_ready');

    await tapText(tester, 'New survey');
    // The message does not follow into the survey.
    expect(find.text('Home is saved.'), findsNothing);
    expect(find.text('Where\'s your router?'), findsOneWidget);
    await tapText(tester, 'Skip');
    expect(find.text('Room 1 of 2'), findsOneWidget);
    expect(find.text('Rooms'), findsNothing);
    expect(find.byTooltip('Floor above'), findsNothing);
    final living = db.rooms.first;
    wifi.rssi = -47;
    await measure(tester, living.left + 2, living.bottom + 2);
    await saveScreen(tester, 'maps_5_measure');

    await goBack(tester);
    expect(find.text('Finish this survey?'), findsOneWidget);
    expect(find.textContaining('You\'ve measured 1 of 2 rooms.'),
        findsOneWidget);
    await saveScreen(tester, 'maps_6_leave');
    await tapText(tester, 'Keep measuring');
    expect(find.text('Living room'), findsOneWidget);

    await goBack(tester);
    await tapText(tester, 'Finish survey');
    expect(find.text('The survey is saved.'), findsOneWidget);
    expect(find.text('Last survey, today'), findsOneWidget);
    expect(find.text('1 of 2 rooms measured'), findsOneWidget);
    expect(find.text('Weakest: Living room, -47\u00A0dBm'), findsOneWidget);
    await saveScreen(tester, 'maps_7_measured');

    await goBack(tester);
    expect(find.text('1 survey, today'), findsOneWidget);
    await saveScreen(tester, 'maps_8_list');
  });

  testWidgets('a new map without rooms is not kept', (tester) async {
    await showMaps(tester);
    await tapText(tester, 'New map');
    await tapText(tester, 'Create map');
    await goBack(tester);
    expect(db.maps, isEmpty);
    expect(find.text('Map your home'), findsOneWidget);
  });

  testWidgets('a name can be typed, and one that is taken is not offered',
      (tester) async {
    await addHome(db);
    await showMaps(tester);
    await tapText(tester, 'New map');
    expect(find.widgetWithText(OutlinedButton, 'Home'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Office'), findsOneWidget);
    await tapText(tester, 'Another name');
    await tester.enterText(find.byType(TextField), '  Grandma ');
    await settle(tester);
    await saveScreen(tester, 'maps_9_typed');
    await tapText(tester, 'Create map');
    expect(db.maps.values.last.name, 'Grandma');
  });

  test('a map that nobody named still has a name', () {
    expect(freeMapName(['Home']), 'Map 1');
    expect(freeMapName(['Map 1', 'Map 2', 'Map 4']), 'Map 3');
  });

  group('a survey', () {
    testWidgets('without readings is not kept', (tester) async {
      await addHome(db);
      await showMap(tester);
      await tapText(tester, 'New survey');
      expect(db.sessions, hasLength(2));
      await goBack(tester);
      expect(find.text('Leave this survey?'), findsOneWidget);
      await tapText(tester, 'Leave');
      expect(db.sessions.keys, ['survey']);
      expect(find.text('The survey is saved.'), findsNothing);
    });

    testWidgets('also asks after the back gesture', (tester) async {
      await addHome(db);
      await showMap(tester);
      await tapText(tester, 'New survey');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Leave this survey?'), findsOneWidget);
      // The same gesture closes the question.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Leave this survey?'), findsNothing);
      expect(find.text('Room 1 of 5'), findsOneWidget);
    });

    testWidgets('that is complete does not ask', (tester) async {
      await db.createMap(SurveyMap(
          id: 'home', name: 'Home', createdAt: DateTime(2026, 12, 21)));
      await db.addRoom(const Room(
          mapId: 'home',
          floor: 0,
          name: 'Studio',
          left: 0,
          bottom: 0,
          width: 5,
          height: 5));
      await showMap(tester);
      await tapText(tester, 'New survey');
      await tapText(tester, 'Skip');
      await measure(tester, 2, 2);
      await goBack(tester);
      expect(find.text('Finish this survey?'), findsNothing);
      expect(find.text('Every room measured'), findsOneWidget);
      expect(find.text('The survey is saved.'), findsOneWidget);
    });

    testWidgets('stops measuring when it asks', (tester) async {
      await addHome(db);
      await showMap(tester);
      await tapText(tester, 'New survey');
      await tester.tapAt(on(tester, 1, 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Back').last);
      await tester.pump(const Duration(seconds: 7));
      await settle(tester);
      expect(find.text('Leave this survey?'), findsOneWidget);
      expect(db.points, hasLength(homeSpots.length));
    });

    testWidgets('can be looked at, continued and deleted', (tester) async {
      await addHome(db);
      await showMap(tester);
      expect(find.text('2 floors, 7 rooms'), findsOneWidget);
      expect(find.text('Last survey, 21\u00A0Dec\u00A02026'), findsOneWidget);
      expect(find.text('5 of 7 rooms measured'), findsOneWidget);
      await saveScreen(tester, 'maps_10_home');

      await tapText(tester, 'Last survey, 21\u00A0Dec\u00A02026');
      expect(find.text('Survey of 21 Dec 2026'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Go on measuring'),
          findsOneWidget);
      await saveScreen(tester, 'maps_11_survey');
      // Looking at it is not measuring, so nothing is asked.
      await goBack(tester);
      expect(find.text('Rooms'), findsOneWidget);
      expect(find.text('The survey is saved.'), findsNothing);

      await tapText(tester, 'Last survey, 21\u00A0Dec\u00A02026');
      await tapText(tester, 'Go on measuring');
      expect(find.text('Room 5 of 5'), findsOneWidget);
      await measure(tester, 7, 7);
      await goBack(tester);
      await tapText(tester, 'Finish survey');
      expect(find.text('6 of 7 rooms measured'), findsOneWidget);
      expect(db.sessions, hasLength(1));

      await tapText(tester, 'Last survey, 21\u00A0Dec\u00A02026');
      await tapText(tester, 'Delete survey');
      expect(find.text('The map stays.'), findsOneWidget);
      await saveScreen(tester, 'maps_12_delete_survey');
      await tapText(tester, 'Delete');
      expect(db.sessions, isEmpty);
      expect(db.points, isEmpty);
      expect(db.rooms, hasLength(homeBoxes.length));
      expect(find.textContaining('None yet.'), findsOneWidget);
    });

    testWidgets('asks for the router once, and the next one knows it',
        (tester) async {
      await addHome(db, measured: false);
      await showMap(tester);
      await tapText(tester, 'New survey');
      expect(find.text('Where\'s your router?'), findsOneWidget);
      await tester.tapAt(on(tester, 0.5, 1));
      await settle(tester);
      await tapText(tester, 'Done');
      await measure(tester, 1, 2);
      await goBack(tester);
      await tapText(tester, 'Finish survey');

      await tapText(tester, 'New survey');
      expect(find.text('Room 1 of 5'), findsOneWidget);
      expect(painter(tester).routers.single.x, closeTo(0.5, 0.01));
      // Moved in the new survey only.
      await tapText(tester, 'Router');
      await tester.tapAt(on(tester, 8.5, 7.5));
      await settle(tester);
      await tapText(tester, 'Done');
      await measure(tester, 7, 7);
      await goBack(tester);
      await tapText(tester, 'Finish survey');
      expect(db.routers.map((r) => r.x.round()), [1, 9]);
    });

    testWidgets('asks nothing when the router was skipped before',
        (tester) async {
      await addHome(db);
      await showMap(tester);
      await tapText(tester, 'New survey');
      expect(find.text('Room 1 of 5'), findsOneWidget);
    });

    testWidgets('asks for the router on a map from before', (tester) async {
      await addHome(db);
      await db.createSession(HeatmapSession(
          id: 'survey',
          mapId: 'home',
          createdAt: DateTime(2026, 12, 21, 14),
          knowsRouters: false));
      await showMap(tester);
      await tapText(tester, 'New survey');
      expect(find.text('Where\'s your router?'), findsOneWidget);
    });

    testWidgets('a double tap starts only one', (tester) async {
      await addHome(db);
      await showMap(tester);
      await tester.tap(find.text('New survey'));
      await tester.tap(find.text('New survey'));
      await settle(tester);
      expect(db.sessions, hasLength(2));
      await goBack(tester);
      await tapText(tester, 'Leave');
      expect(find.text('New survey'), findsOneWidget);
    });

    testWidgets('of the same day has its time', (tester) async {
      await addHome(db);
      for (final (id, day, hour) in [('b', 21, 9), ('c', 2, 9)]) {
        await db.createSession(HeatmapSession(
            id: id,
            mapId: 'home',
            createdAt: DateTime(2026, 12, day, hour, 5)));
        await db.addPoint(_reading(id, 1, 1));
      }
      await showMap(tester);
      expect(find.text('Last survey, 21\u00A0Dec\u00A02026, 2:00\u00A0PM'), findsOneWidget);
      expect(find.text('21\u00A0Dec\u00A02026, 9:05\u00A0AM'), findsOneWidget);
      expect(find.text('2\u00A0Dec\u00A02026'), findsOneWidget);
      await saveScreen(tester, 'maps_13_several');
    });
  });

  testWidgets('a change of the rooms shows on the map', (tester) async {
    await addHome(db);
    await showMap(tester);
    await tapText(tester, 'Edit rooms');
    await tapPlus(tester, 'Add a room above Bedroom');
    await tapText(tester, 'Done');
    await tapText(tester, 'Save map');
    expect(find.text('2 floors, 8 rooms'), findsOneWidget);
    // Nothing was measured there yet.
    expect(find.text('5 of 8 rooms measured'), findsOneWidget);
  });

  testWidgets('a map without rooms leads to adding them', (tester) async {
    await db.createMap(SurveyMap(
        id: 'home', name: 'Home', createdAt: DateTime(2026, 12, 21)));
    await showMap(tester);
    expect(find.text('No rooms yet'), findsOneWidget);
    expect(find.text('New survey'), findsNothing);
    await saveScreen(tester, 'maps_14_no_rooms');
    await tapText(tester, 'Add rooms');
    await goBack(tester);
    // It was there before, so it stays.
    expect(db.maps, hasLength(1));
    expect(find.text('Add rooms'), findsOneWidget);
  });

  testWidgets('a map can be renamed and deleted', (tester) async {
    await addHome(db);
    await showMaps(tester);
    expect(find.text('1 survey, on 21\u00A0Dec\u00A02026'), findsOneWidget);
    await tester.tap(find.byTooltip('Rename or delete Home'));
    await settle(tester);
    await saveScreen(tester, 'maps_15_menu');
    await tapText(tester, 'Rename');
    await tester.enterText(find.byType(TextField), 'Our house');
    await tapText(tester, 'Save');
    expect(find.text('Our house'), findsOneWidget);

    // The same on its own screen.
    await tapText(tester, 'Our house');
    await tester.tap(find.byTooltip('Rename or delete this map'));
    await settle(tester);
    await tapText(tester, 'Delete map');
    expect(find.text('Its rooms and its survey will be gone.'),
        findsOneWidget);
    await saveScreen(tester, 'maps_16_delete');
    await tapText(tester, 'Cancel');
    expect(db.maps, hasLength(1));

    await tester.tap(find.byTooltip('Rename or delete this map'));
    await settle(tester);
    await tapText(tester, 'Delete map');
    await tapText(tester, 'Delete');
    expect(db.maps, isEmpty);
    expect(find.text('Map your home'), findsOneWidget);
  });

  testWidgets('a map from before version 1.1 has a picture too',
      (tester) async {
    await db.createMap(SurveyMap(
        id: 'home', name: 'Survey 3/1', createdAt: DateTime(2026, 3, 1)));
    await db.createSession(HeatmapSession(
        id: 'a', mapId: 'home', createdAt: DateTime(2026, 3, 1)));
    db.walls.addAll(const [
      WallSegment(mapId: 'home', x1: 0, y1: 0, x2: 8, y2: 0),
      WallSegment(mapId: 'home', x1: 8, y1: 0, x2: 8, y2: 6),
    ]);
    await db.addPoint(_reading('a', 2, 3));
    await db.addPoint(_reading('a', 6, 4, rssi: -80));
    await showMap(tester);
    expect(find.text('2 spots measured'), findsOneWidget);
    expect(find.text('Weakest spot, -80\u00A0dBm'), findsOneWidget);
    expect(find.text('New survey'), findsOneWidget);
    await saveScreen(tester, 'maps_17_old');
  });

  test('the picture shows a floor with something on it', () {
    Room on(int floor) => Room(
        mapId: 'a', floor: floor, left: 0, bottom: 0, width: 3, height: 3);
    expect(pictureFloor([]), 0);
    expect(pictureFloor([on(-1), on(0), on(1)]), 0);
    expect(pictureFloor([on(2), on(1)]), 1);
    expect(pictureFloor([on(0), on(1)], [_reading('a', 1, 1, floor: 1)]), 1);
  });
}
