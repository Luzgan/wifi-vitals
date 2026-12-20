import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wifi_measure/features/heatmap/data/heatmap_database.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

import 'survey_fakes.dart';

/// Recording a survey into a real database.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const interval = Duration(milliseconds: 40);
  late Directory folder;
  late HeatmapDatabase db;
  late FakePosition position;
  late FakeWifi wifi;
  late HeatmapRecordingNotifier survey;
  late bool screenOn;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('survey_test');
    db = HeatmapDatabase(path: '${folder.path}/heatmap.db');
    position = FakePosition();
    wifi = FakeWifi();
    screenOn = false;
    survey = HeatmapRecordingNotifier(
      db: db,
      wifiService: wifi,
      positionService: position,
      sampleInterval: interval,
      keepScreenOn: (on) => screenOn = on,
    );
  });

  tearDown(() async {
    survey.dispose();
    await (await db.database).close();
    folder.deleteSync(recursive: true);
  });

  /// Wait until [count] more readings are stored.
  Future<void> readings(int count) async {
    final goal = survey.state.points.length + count;
    final limit = DateTime.now().add(const Duration(seconds: 10));
    while (survey.state.points.length < goal) {
      if (DateTime.now().isAfter(limit)) fail('No new readings');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> walk(List<(double, double)> path) async {
    for (final (x, y) in path) {
      position.moveTo(x, y);
      await readings(2); // the first may have begun before the move
    }
  }

  test('"same spot" moves the stored points, and they stay moved', () async {
    await survey.startRecording();
    await readings(1);
    await walk([(0, 5), (5, 5), (5, 0), (1, 1)]);
    final id = survey.state.session!.id;
    final recorded = await db.getPoints(id);
    expect(recorded.last.x, 1);

    final result = await survey.stopRecording();
    expect(result.canLoopClose, isTrue);
    expect(result.distanceToStart, closeTo(1.41, 0.01));
    await survey.applyLoopClosure();

    // Read by a new connection, as after a restart of the app.
    await (await db.database).close();
    db = HeatmapDatabase(path: '${folder.path}/heatmap.db');
    final stored = await db.getPoints(id);
    expect(stored.length, greaterThanOrEqualTo(recorded.length));
    expect(stored.first.x, 0);
    expect(stored.last.x, closeTo(0, 1e-9));
    expect(stored.last.y, closeTo(0, 1e-9));
  });

  test('a resumed survey goes on from the same place', () async {
    await survey.startRecording();
    await readings(1);
    await walk([(3, 4)]);

    survey.pauseRecording();
    await Future<void>.delayed(interval * 3);
    final paused = survey.state.points.length;
    await Future<void>.delayed(interval * 3);
    expect(survey.state.points.length, paused);

    survey.resumeRecording();
    await readings(2);
    expect(survey.state.points.last.x, 3);
    expect(survey.state.points.last.y, 4);
  });

  test('pausing and resuming quickly leaves one recording loop', () async {
    await survey.startRecording();
    await readings(1);
    for (var i = 0; i < 5; i++) {
      survey.pauseRecording();
      survey.resumeRecording();
    }
    await Future<void>.delayed(interval);
    final before = wifi.readings;
    await Future<void>.delayed(interval * 10);
    // One loop takes 10 readings in this time, six loops would take 60.
    expect(wifi.readings - before, lessThanOrEqualTo(12));
  });

  test('a place without WiFi is recorded as one', () async {
    await survey.startRecording();
    await readings(1);
    wifi.rssi = null;
    await walk([(2, 0)]);
    wifi.rssi = -60;
    await walk([(4, 0)]);

    final points = await db.getPoints(survey.state.session!.id);
    final dead = points.where((p) => !p.connected);
    expect(dead, isNotEmpty);
    expect(dead.last.x, 2);
    expect(dead.last.rssi, -100);
    expect(points.last.connected, isTrue);
    expect(points.last.rssi, -60);
  });

  test('every reading is on floor 0 while multi-floor is off', () async {
    await survey.startRecording();
    await readings(2);
    final points = await db.getPoints(survey.state.session!.id);
    expect(points.map((p) => p.floor).toSet(), {0});
  });

  test('deleting leaves nothing behind and turns everything off', () async {
    await survey.startRecording();
    expect(screenOn, isTrue);
    await readings(2);
    await survey.discard();

    expect(screenOn, isFalse);
    expect(position.sensorsOn, isFalse);
    expect(survey.state.phase, RecordingPhase.idle);
    expect(await db.getSessions(), isEmpty);
    expect(await (await db.database).query('points'), isEmpty);
  });

  test('leaving while the survey is starting leaves nothing behind', () async {
    final starting = survey.startRecording();
    await survey.discard();
    await starting;
    expect(screenOn, isFalse);
    expect(position.sensorsOn, isFalse);
    expect(await db.getSessions(), isEmpty);
  });

  test('a survey stopped before the first reading is not kept', () async {
    final gate = Completer<void>();
    wifi.gate = gate.future;
    await survey.startRecording();
    final stopping = survey.stopRecording();
    gate.complete();
    await stopping;

    expect(survey.state.points, isEmpty);
    await survey.finalize();
    expect(await db.getSessions(), isEmpty);
  });

  test('starting twice records one survey', () async {
    await Future.wait([survey.startRecording(), survey.startRecording()]);
    expect(await db.getSessions(), hasLength(1));
  });

  test('surveys from before this version open with all their points', () async {
    final path = '${folder.path}/old.db';
    final old = await openDatabase(path, version: 2,
        onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE sessions (
          id TEXT PRIMARY KEY, name TEXT NOT NULL, createdAt TEXT NOT NULL,
          stepLength REAL NOT NULL DEFAULT 0.7)''');
      await db.execute('''
        CREATE TABLE points (
          id INTEGER PRIMARY KEY AUTOINCREMENT, sessionId TEXT NOT NULL,
          x REAL NOT NULL, y REAL NOT NULL, floor INTEGER NOT NULL DEFAULT 0,
          rssi INTEGER NOT NULL, ssid TEXT, bssid TEXT, frequency INTEGER,
          latency REAL, packetLoss REAL, jitter REAL, timestamp TEXT NOT NULL)
      ''');
    });
    await old.insert('sessions', {
      'id': 'a',
      'name': 'Old',
      'createdAt': '2026-03-01T10:00:00',
    });
    await old.insert('points', {
      'sessionId': 'a',
      'x': 1.5,
      'y': 2,
      'floor': -1,
      'rssi': -61,
      'timestamp': '2026-03-01T10:00:01',
    });
    await old.close();

    final upgraded = HeatmapDatabase(path: path);
    final point = (await upgraded.getPoints('a')).single;
    expect(point.rssi, -61);
    expect(point.connected, isTrue);
    await (await upgraded.database).close();
  });
}
