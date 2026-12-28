import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wifi_measure/features/heatmap/data/heatmap_database.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_map.dart';
import 'package:wifi_measure/features/heatmap/providers/survey_controller.dart';

import 'survey_fakes.dart';

/// Maps and surveys in a real database.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory folder;
  late HeatmapDatabase db;
  late FakeWifi wifi;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('survey_test');
    db = HeatmapDatabase(path: '${folder.path}/heatmap.db');
    wifi = FakeWifi();
  });

  tearDown(() async {
    await (await db.database).close();
    folder.deleteSync(recursive: true);
  });

  Future<SurveyController> open(String mapId, {String? survey}) async {
    final controller = SurveyController(
        plan: (mapId: mapId, sessionId: survey), db: db, wifi: wifi);
    while (controller.state.loading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    addTearDown(() {
      if (controller.mounted) controller.dispose();
    });
    return controller;
  }

  Future<void> addSurvey(String id, {int day = 21}) => db.createSession(
      HeatmapSession(
          id: id, mapId: 'home', createdAt: DateTime(2026, 12, day)));

  /// A map with a survey.
  Future<SurveyController> create() async {
    await db.createMap(SurveyMap(
        id: 'home', name: 'Home', createdAt: DateTime(2026, 12, 21)));
    await addSurvey('first');
    return open('home', survey: 'first');
  }

  Room box(int floor, {String name = ''}) => Room(
        mapId: 'home',
        floor: floor,
        name: name,
        left: 0,
        bottom: 0,
        width: 4,
        height: 3,
      );

  test('a home with two floors is there again after a restart', () async {
    final survey = await create();
    expect(survey.state.floors.single.name, 'Ground floor');

    final kitchen = await survey.addRoom(box(0));
    await survey.updateRoom(kitchen.copyWith(name: 'Kitchen', width: 5));
    await survey.addFloor(above: true);
    expect(survey.state.floor, 1);
    await survey.addRoom(box(1, name: 'Bedroom'));
    await survey.renameFloor(1, 'Upstairs');
    wifi.rssi = -71;
    await survey.measure(2, 1.5);

    // Read by a new connection.
    await (await db.database).close();
    db = HeatmapDatabase(path: '${folder.path}/heatmap.db');
    final again = (await open('home', survey: 'first')).state;
    expect(again.floors.map((f) => f.name), ['Ground floor', 'Upstairs']);
    expect(again.roomsOn(0).single.name, 'Kitchen');
    expect(again.roomsOn(0).single.width, 5);
    expect(again.roomsOn(1).single.name, 'Bedroom');
    expect(again.pointsOn(0), isEmpty);
    expect(again.pointsOn(1).single.rssi, -71);
    expect(again.map!.name, 'Home');
  });

  test('a map keeps its rooms for every survey', () async {
    final first = await create();
    await first.addRoom(box(0, name: 'Kitchen'));
    await first.measure(1, 1);
    await addSurvey('second', day: 22);
    // One in which nothing was measured does not count.
    expect((await db.getSessions('home')).single.id, 'first');

    wifi.rssi = -70;
    final second = await open('home', survey: 'second');
    expect(second.state.rooms.single.name, 'Kitchen');
    expect(second.state.points, isEmpty);
    await second.measure(2, 2);
    expect((await db.getPoints('first')).single.rssi, -50);
    expect((await db.getPoints('second')).single.rssi, -70);
    // The newest first.
    expect((await db.getSessions('home')).map((s) => s.id),
        ['second', 'first']);

    await db.deleteSession('first');
    expect((await db.getRooms('home')).single.name, 'Kitchen');
    expect((await db.getSessions('home')).single.id, 'second');
  });

  test('a map can be renamed, and changed without a survey', () async {
    await create();
    await db.renameMap('home', 'Our house');
    final rooms = await open('home');
    expect(rooms.state.map!.name, 'Our house');
    expect(rooms.state.session, isNull);
    await rooms.addRoom(box(0));
    expect(await db.getRooms('home'), hasLength(1));
  });

  test('a survey begins on a floor with rooms', () async {
    final survey = await create();
    await survey.addFloor(above: true);
    await survey.addRoom(box(1));
    expect((await open('home', survey: 'first')).state.floor, 1);
    expect((await open('home')).state.floor, 0);
  });

  test('floors can go down too', () async {
    final survey = await create();
    await survey.addFloor(above: false);
    await survey.addFloor(above: true);
    expect(survey.state.floors.map((f) => f.level), [-1, 0, 1]);
  });

  test('deleting a floor takes its rooms and readings along', () async {
    final survey = await create();
    await survey.addRoom(box(0, name: 'Kitchen'));
    await survey.addFloor(above: true);
    await survey.addRoom(box(1, name: 'Bedroom'));
    await survey.measure(1, 1);
    expect(await db.isMeasured('home', 1), isTrue);
    expect(await db.isMeasured('home', 0), isFalse);
    await survey.deleteFloor(1);

    expect(survey.state.floor, 0);
    expect((await db.getFloors('home')).single.level, 0);
    expect((await db.getRooms('home')).single.name, 'Kitchen');
    // Nothing is left of the survey.
    expect(await db.getPoints('first'), isEmpty);
    expect(await db.getSession('first'), isNull);

    // The last floor stays.
    await survey.deleteFloor(0);
    expect(await db.getFloors('home'), hasLength(1));
  });

  test('every survey keeps its own routers', () async {
    final first = await create();
    await first.measure(1, 1);
    final router = await first.addRouter(0.5, 2);
    await first.addFloor(above: true);
    await first.addRouter(3, 3);
    expect(first.state.routersOn(0).single.x, 0.5);
    expect(first.state.routersOn(1).single.y, 3);

    await db.createSession(
      HeatmapSession(
          id: 'second', mapId: 'home', createdAt: DateTime(2026, 12, 22)),
      routers: await db.getRouters('first'),
    );
    final second = await open('home', survey: 'second');
    await second.measure(1, 1);
    expect(second.state.routers.map((r) => (r.floor, r.x, r.y)),
        [(0, 0.5, 2.0), (1, 3.0, 3.0)]);
    await second.moveRouter(second.state.routers.first.copyWith(x: 4));
    await second.deleteRouter(second.state.routers.last.id!);
    expect((await db.getRouters('second')).single.x, 4);

    // The first one stayed as it was.
    expect((await db.getRouters('first')).map((r) => r.id).first, router.id);
    expect((await db.getRouters('first')).map((r) => r.x), [0.5, 3]);

    // A floor takes its routers along, and a survey too.
    await first.deleteFloor(1);
    expect(first.state.routers, hasLength(1));
    expect(await db.getRouters('first'), hasLength(1));
    await db.deleteSession('first');
    expect((await (await db.database).query('routers')).single['sessionId'],
        'second');
  });

  test('the first 3 seconds do not count', () async {
    final survey = await create();
    wifi.rssi = -40; // still from the place before
    final measuring = survey.measure(2, 2);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(survey.state.measuring, isNotNull);
    expect(wifi.readings, 0);
    wifi.rssi = -70;
    expect((await measuring)!.rssi, -70);
    expect(wifi.readings, 7);
    expect(survey.state.measuring, isNull);
  });

  test('a canceled measurement stores nothing', () async {
    final survey = await create();
    final measuring = survey.measure(2, 2);
    survey.cancelMeasuring();
    expect(await measuring, isNull);
    expect(await db.getPoints('first'), isEmpty);
  });

  test('a second tap replaces the first', () async {
    final survey = await create();
    final first = survey.measure(1, 1);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final second = survey.measure(3, 3);
    expect(await first, isNull);
    expect((await second)!.x, 3);
    expect(survey.state.points, hasLength(1));
  });

  test('a place without WiFi is stored as one', () async {
    final survey = await create();
    wifi.rssi = null;
    final point = await survey.measure(1, 1);
    expect(point!.connected, isFalse);
    expect((await db.getPoints('first')).single.connected, isFalse);
  });

  test('deleting a map leaves nothing behind', () async {
    final survey = await create();
    await survey.addRoom(box(0));
    await survey.measure(1, 1);
    await survey.addRouter(1, 1);
    survey.dispose();
    final real = await db.database;
    await real.insert(
        'walls', {'mapId': 'home', 'x1': 0, 'y1': 0, 'x2': 3, 'y2': 0});
    await db.createMap(SurveyMap(
        id: 'other', name: 'Other', createdAt: DateTime(2026, 12, 22)));
    expect((await db.getMaps()).map((m) => m.id), ['other', 'home']);

    await db.deleteMap('home');
    expect((await db.getMaps()).single.id, 'other');
    expect((await real.query('floors')).single['mapId'], 'other');
    for (final table in [
      'sessions', 'rooms', 'points', 'routers', 'walls', 'labels', //
    ]) {
      expect(await real.query(table), isEmpty, reason: table);
    }
  });

  for (final version in [2, 3]) {
    test('surveys from database version $version still open', () async {
      final path = '${folder.path}/old.db';
      final connected =
          version == 3 ? 'connected INTEGER NOT NULL DEFAULT 1,' : '';
      final old = await openDatabase(path, version: version,
          onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE sessions (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, createdAt TEXT NOT NULL,
            stepLength REAL NOT NULL DEFAULT 0.7)''');
        await db.execute('''
          CREATE TABLE points (
            id INTEGER PRIMARY KEY AUTOINCREMENT, sessionId TEXT NOT NULL,
            x REAL NOT NULL, y REAL NOT NULL, floor INTEGER NOT NULL DEFAULT 0,
            rssi INTEGER NOT NULL, $connected ssid TEXT, bssid TEXT,
            frequency INTEGER, latency REAL, packetLoss REAL, jitter REAL,
            timestamp TEXT NOT NULL)''');
        await db.execute('''
          CREATE TABLE walls (
            id INTEGER PRIMARY KEY AUTOINCREMENT, sessionId TEXT NOT NULL,
            x1 REAL NOT NULL, y1 REAL NOT NULL, x2 REAL NOT NULL,
            y2 REAL NOT NULL)''');
        await db.execute('''
          CREATE TABLE labels (
            id INTEGER PRIMARY KEY AUTOINCREMENT, sessionId TEXT NOT NULL,
            x REAL NOT NULL, y REAL NOT NULL, name TEXT NOT NULL)''');
      });
      await old.insert('sessions',
          {'id': 'a', 'name': 'Old', 'createdAt': '2026-03-01T10:00:00'});
      await old.insert('points', {
        'sessionId': 'a',
        'x': 1.5,
        'y': 2,
        'floor': -1, // from air pressure
        'rssi': -61,
        'timestamp': '2026-03-01T10:00:01',
      });
      await old.insert('walls',
          {'sessionId': 'a', 'x1': 0, 'y1': 0, 'x2': 3, 'y2': 0});
      await old.insert(
          'labels', {'sessionId': 'a', 'x': 1, 'y': 1, 'name': 'Kitchen'});
      await old.close();

      db = HeatmapDatabase(path: path);
      expect((await db.getMaps()).single.name, 'Old');
      final session = (await db.getSessions('a')).single;
      expect(session.createdAt, DateTime(2026, 3, 1, 10));
      expect(session.knowsRouters, isFalse);
      final survey = (await open('a', survey: session.id)).state;
      expect(survey.floors.single.name, 'Ground floor');
      expect(survey.pointsOn(0).single.rssi, -61);
      expect(survey.pointsOn(0).single.connected, isTrue);
      expect(survey.oldWallsOn(0), hasLength(1));
      expect(survey.oldLabelsOn(0).single.name, 'Kitchen');

      // And new ones can be made next to them.
      await db.createMap(SurveyMap(
          id: 'home', name: 'Home', createdAt: DateTime(2026, 12, 21)));
      await addSurvey('first');
      await (await open('home', survey: 'first')).addRoom(box(0));
      expect(await db.getMaps(), hasLength(2));
    });
  }

  test('surveys from database version 5 have no routers yet', () async {
    final path = '${folder.path}/old.db';
    final old =
        await openDatabase(path, version: 5, onCreate: (db, _) async {
      for (final table in [
        "maps (id TEXT PRIMARY KEY, name TEXT NOT NULL, "
            "createdAt TEXT NOT NULL)",
        "floors (mapId TEXT NOT NULL, level INTEGER NOT NULL, "
            "name TEXT NOT NULL, PRIMARY KEY (mapId, level))",
        "rooms (id INTEGER PRIMARY KEY AUTOINCREMENT, mapId TEXT NOT NULL, "
            "floor INTEGER NOT NULL, name TEXT NOT NULL, x REAL NOT NULL, "
            "y REAL NOT NULL, width REAL NOT NULL, height REAL NOT NULL)",
        "walls (id INTEGER PRIMARY KEY AUTOINCREMENT, mapId TEXT NOT NULL, "
            "x1 REAL NOT NULL, y1 REAL NOT NULL, x2 REAL NOT NULL, "
            "y2 REAL NOT NULL)",
        "labels (id INTEGER PRIMARY KEY AUTOINCREMENT, mapId TEXT NOT NULL, "
            "x REAL NOT NULL, y REAL NOT NULL, name TEXT NOT NULL)",
        "sessions (id TEXT PRIMARY KEY, mapId TEXT NOT NULL, "
            "createdAt TEXT NOT NULL)",
        "points (id INTEGER PRIMARY KEY AUTOINCREMENT, "
            "sessionId TEXT NOT NULL, x REAL NOT NULL, y REAL NOT NULL, "
            "floor INTEGER NOT NULL DEFAULT 0, rssi INTEGER NOT NULL, "
            "connected INTEGER NOT NULL DEFAULT 1, ssid TEXT, bssid TEXT, "
            "frequency INTEGER, latency REAL, packetLoss REAL, jitter REAL, "
            "timestamp TEXT NOT NULL)",
      ]) {
        await db.execute('CREATE TABLE $table');
      }
    });
    await old.insert('maps',
        {'id': 'home', 'name': 'Home', 'createdAt': '2026-12-20T10:00:00'});
    await old
        .insert('floors', {'mapId': 'home', 'level': 0, 'name': 'Ground'});
    await old.insert('sessions',
        {'id': 'a', 'mapId': 'home', 'createdAt': '2026-12-20T10:00:00'});
    await old.insert('points', {
      'sessionId': 'a',
      'x': 1.5,
      'y': 2,
      'rssi': -61,
      'timestamp': '2026-12-20T10:00:01',
    });
    await old.close();

    db = HeatmapDatabase(path: path);
    expect((await db.getSessions('home')).single.knowsRouters, isFalse);
    final survey = await open('home', survey: 'a');
    expect(survey.state.points.single.rssi, -61);
    expect(survey.state.routers, isEmpty);
    await survey.addRouter(1, 2);
    expect((await db.getRouters('a')).single.y, 2);
    await addSurvey('new');
    expect((await db.getSession('new'))!.knowsRouters, isTrue);
  });

  test('surveys from database version 4 become maps', () async {
    final path = '${folder.path}/old.db';
    final old =
        await openDatabase(path, version: 4, onCreate: (db, _) async {
      for (final table in [
        "sessions (id TEXT PRIMARY KEY, name TEXT NOT NULL, "
            "createdAt TEXT NOT NULL, stepLength REAL NOT NULL DEFAULT 0.7)",
        "points (id INTEGER PRIMARY KEY AUTOINCREMENT, "
            "sessionId TEXT NOT NULL, x REAL NOT NULL, y REAL NOT NULL, "
            "floor INTEGER NOT NULL DEFAULT 0, rssi INTEGER NOT NULL, "
            "connected INTEGER NOT NULL DEFAULT 1, ssid TEXT, bssid TEXT, "
            "frequency INTEGER, latency REAL, packetLoss REAL, jitter REAL, "
            "timestamp TEXT NOT NULL, "
            "FOREIGN KEY (sessionId) REFERENCES sessions(id) "
            "ON DELETE CASCADE)",
        "walls (id INTEGER PRIMARY KEY AUTOINCREMENT, "
            "sessionId TEXT NOT NULL, x1 REAL NOT NULL, y1 REAL NOT NULL, "
            "x2 REAL NOT NULL, y2 REAL NOT NULL)",
        "labels (id INTEGER PRIMARY KEY AUTOINCREMENT, "
            "sessionId TEXT NOT NULL, x REAL NOT NULL, y REAL NOT NULL, "
            "name TEXT NOT NULL)",
        "floors (sessionId TEXT NOT NULL, level INTEGER NOT NULL, "
            "name TEXT NOT NULL, PRIMARY KEY (sessionId, level))",
        "rooms (id INTEGER PRIMARY KEY AUTOINCREMENT, "
            "sessionId TEXT NOT NULL, floor INTEGER NOT NULL, "
            "name TEXT NOT NULL, x REAL NOT NULL, y REAL NOT NULL, "
            "width REAL NOT NULL, height REAL NOT NULL)",
      ]) {
        await db.execute('CREATE TABLE $table');
      }
    });
    for (final (id, day) in [('a', 20), ('b', 21)]) {
      await old.insert('sessions', {
        'id': id,
        'name': 'Survey 12/$day',
        'createdAt': '2026-12-${day}T10:00:00',
      });
      for (final level in [0, 1]) {
        await old.insert('floors',
            {'sessionId': id, 'level': level, 'name': 'Floor $level of $id'});
      }
      await old.insert('rooms', {
        'id': day,
        'sessionId': id,
        'floor': 1,
        'name': 'Kitchen',
        'x': 0,
        'y': 0,
        'width': 4,
        'height': 3,
      });
    }
    await old.insert('points', {
      'sessionId': 'a',
      'x': 1.5,
      'y': 2,
      'floor': 1,
      'rssi': -61,
      'timestamp': '2026-12-20T10:00:01',
    });
    await old.close();

    db = HeatmapDatabase(path: path);
    expect((await db.getMaps()).map((m) => m.name),
        ['Survey 12/21', 'Survey 12/20']);
    // Nothing was measured in the other one, so only its rooms are kept.
    expect(await db.getSessions('b'), isEmpty);
    expect(await db.getSession('b'), isNull);
    final rooms = (await open('b')).state;
    expect(rooms.floors.map((f) => f.name), ['Floor 0 of b', 'Floor 1 of b']);
    expect(rooms.roomsOn(1).single.id, 21);

    final survey = (await open('a', survey: 'a')).state;
    expect(survey.pointsOn(1).single.rssi, -61);
    expect(survey.roomsOn(1).single.name, 'Kitchen');

    // Rooms and surveys can still be added.
    final again = await open('a', survey: 'a');
    await again.addRouter(1, 2);
    expect(await db.getRouters('a'), hasLength(1));
    expect((await again.addRoom(box(0))).id, greaterThan(21));
    await again.measure(1, 1);
    expect(await db.getPoints('a'), hasLength(2));
  });
}
