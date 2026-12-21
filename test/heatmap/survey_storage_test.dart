import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wifi_measure/features/heatmap/data/heatmap_database.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/providers/survey_controller.dart';

import 'survey_fakes.dart';

/// Surveys in a real database.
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

  Future<SurveyController> open(String id) async {
    final survey = SurveyController(id: id, db: db, wifi: wifi);
    while (survey.state.loading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    addTearDown(() {
      if (survey.mounted) survey.dispose();
    });
    return survey;
  }

  Future<SurveyController> create() async {
    await db.createSession(HeatmapSession(
        id: 'home', name: 'Home', createdAt: DateTime(2026, 12, 21)));
    return open('home');
  }

  Room box(int floor, {String name = ''}) => Room(
        sessionId: 'home',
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
    final again = (await open('home')).state;
    expect(again.floors.map((f) => f.name), ['Ground floor', 'Upstairs']);
    expect(again.roomsOn(0).single.name, 'Kitchen');
    expect(again.roomsOn(0).single.width, 5);
    expect(again.roomsOn(1).single.name, 'Bedroom');
    expect(again.pointsOn(0), isEmpty);
    expect(again.pointsOn(1).single.rssi, -71);
    expect((await db.getSessions()).single.pointCount, 1);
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
    await survey.deleteFloor(1);

    expect(survey.state.floor, 0);
    expect((await db.getFloors('home')).single.level, 0);
    expect((await db.getRooms('home')).single.name, 'Kitchen');
    expect(await db.getPoints('home'), isEmpty);

    // The last floor stays.
    await survey.deleteFloor(0);
    expect(await db.getFloors('home'), hasLength(1));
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
    expect(await db.getPoints('home'), isEmpty);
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
    expect((await db.getPoints('home')).single.connected, isFalse);
  });

  test('deleting a survey leaves nothing behind', () async {
    final survey = await create();
    await survey.addRoom(box(0));
    await survey.measure(1, 1);
    survey.dispose();
    await db.deleteSession('home');
    for (final table in ['sessions', 'floors', 'rooms', 'points']) {
      expect(await (await db.database).query(table), isEmpty, reason: table);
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
      final survey = (await open('a')).state;
      expect(survey.floors.single.name, 'Ground floor');
      expect(survey.pointsOn(0).single.rssi, -61);
      expect(survey.pointsOn(0).single.connected, isTrue);
      expect(survey.oldWallsOn(0), hasLength(1));
      expect(survey.oldLabelsOn(0).single.name, 'Kitchen');

      // And new ones can be made next to them.
      await db.createSession(HeatmapSession(
          id: 'new', name: 'New', createdAt: DateTime(2026, 12, 21)));
      expect(await db.getSessions(), hasLength(2));
    });
  }
}
