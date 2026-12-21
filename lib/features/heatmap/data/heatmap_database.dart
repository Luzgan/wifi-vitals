import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'models/heatmap_point.dart';
import 'models/heatmap_session.dart';
import 'models/room.dart';
import 'models/room_label.dart';
import 'models/survey_floor.dart';
import 'models/wall_segment.dart';

class HeatmapDatabase {
  /// Where the database file is. Null means the app's own folder.
  final String? path;

  Future<Database>? _db;

  HeatmapDatabase({this.path});

  Future<Database> get database => _db ??= _open();

  Future<Database> _open() async {
    final file = path ??
        '${(await getApplicationDocumentsDirectory()).path}/heatmap.db';
    return openDatabase(
      file,
      version: 4,
      onCreate: (db, version) async {
        await _createAllTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2Tables(db);
        }
        if (oldVersion < 3) {
          await db.execute(
              'ALTER TABLE points ADD COLUMN connected INTEGER NOT NULL DEFAULT 1');
        }
        if (oldVersion < 4) {
          await _createPlanTables(db);
          // Older surveys had one map. Floor numbers in their readings came
          // from air pressure and mean nothing.
          await db.update('points', {'floor': 0});
          final sessions = await db.query('sessions', columns: ['id']);
          for (final session in sessions) {
            await db.insert('floors',
                SurveyFloor.named(session['id'] as String, 0).toMap());
          }
        }
      },
    );
  }

  Future<void> _createAllTables(Database db) async {
    await db.execute('''
      CREATE TABLE sessions (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        stepLength REAL NOT NULL DEFAULT 0.7
      )
    ''');
    await db.execute('''
      CREATE TABLE points (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sessionId TEXT NOT NULL,
        x REAL NOT NULL,
        y REAL NOT NULL,
        floor INTEGER NOT NULL DEFAULT 0,
        rssi INTEGER NOT NULL,
        connected INTEGER NOT NULL DEFAULT 1,
        ssid TEXT,
        bssid TEXT,
        frequency INTEGER,
        latency REAL,
        packetLoss REAL,
        jitter REAL,
        timestamp TEXT NOT NULL,
        FOREIGN KEY (sessionId) REFERENCES sessions(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_points_session ON points(sessionId)');
    await _createV2Tables(db);
    await _createPlanTables(db);
  }

  Future<void> _createPlanTables(Database db) async {
    await db.execute('''
      CREATE TABLE floors (
        sessionId TEXT NOT NULL,
        level INTEGER NOT NULL,
        name TEXT NOT NULL,
        PRIMARY KEY (sessionId, level),
        FOREIGN KEY (sessionId) REFERENCES sessions(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE rooms (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sessionId TEXT NOT NULL,
        floor INTEGER NOT NULL,
        name TEXT NOT NULL,
        x REAL NOT NULL,
        y REAL NOT NULL,
        width REAL NOT NULL,
        height REAL NOT NULL,
        FOREIGN KEY (sessionId) REFERENCES sessions(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS walls (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sessionId TEXT NOT NULL,
        x1 REAL NOT NULL,
        y1 REAL NOT NULL,
        x2 REAL NOT NULL,
        y2 REAL NOT NULL,
        FOREIGN KEY (sessionId) REFERENCES sessions(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS labels (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sessionId TEXT NOT NULL,
        x REAL NOT NULL,
        y REAL NOT NULL,
        name TEXT NOT NULL,
        FOREIGN KEY (sessionId) REFERENCES sessions(id) ON DELETE CASCADE
      )
    ''');
  }

  // ── Sessions ──

  /// Store a new survey with its first, empty floor.
  Future<void> createSession(HeatmapSession session) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('sessions', session.toMap());
      await txn.insert('floors', SurveyFloor.named(session.id, 0).toMap());
    });
  }

  Future<List<HeatmapSession>> getSessions() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT s.*, COUNT(p.id) as pointCount
      FROM sessions s
      LEFT JOIN points p ON p.sessionId = s.id
      GROUP BY s.id
      ORDER BY s.createdAt DESC
    ''');
    return rows
        .map((r) => HeatmapSession.fromMap(r,
            pointCount: (r['pointCount'] as int?) ?? 0))
        .toList();
  }

  Future<HeatmapSession?> getSession(String id) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT s.*, COUNT(p.id) as pointCount
      FROM sessions s
      LEFT JOIN points p ON p.sessionId = s.id
      WHERE s.id = ?
      GROUP BY s.id
    ''', [id]);
    if (rows.isEmpty) return null;
    return HeatmapSession.fromMap(rows.first,
        pointCount: (rows.first['pointCount'] as int?) ?? 0);
  }

  Future<void> renameSession(String id, String newName) async {
    final db = await database;
    await db.update('sessions', {'name': newName},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteSession(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in ['rooms', 'floors', 'walls', 'labels', 'points']) {
        await txn.delete(table, where: 'sessionId = ?', whereArgs: [id]);
      }
      await txn.delete('sessions', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ── Floors ──

  Future<List<SurveyFloor>> getFloors(String sessionId) async {
    final db = await database;
    final rows = await db.query('floors',
        where: 'sessionId = ?', whereArgs: [sessionId], orderBy: 'level ASC');
    return rows.map(SurveyFloor.fromMap).toList();
  }

  /// Add a floor, or rename the one with the same level.
  Future<void> saveFloor(SurveyFloor floor) async {
    final db = await database;
    await db.insert('floors', floor.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Delete a floor with everything on it.
  Future<void> deleteFloor(String sessionId, int level) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in ['rooms', 'points']) {
        await txn.delete(table,
            where: 'sessionId = ? AND floor = ?',
            whereArgs: [sessionId, level]);
      }
      await txn.delete('floors',
          where: 'sessionId = ? AND level = ?', whereArgs: [sessionId, level]);
    });
  }

  // ── Rooms ──

  Future<List<Room>> getRooms(String sessionId) async {
    final db = await database;
    final rows = await db.query('rooms',
        where: 'sessionId = ?', whereArgs: [sessionId], orderBy: 'id ASC');
    return rows.map(Room.fromMap).toList();
  }

  /// Store a new room and return its id.
  Future<int> addRoom(Room room) async {
    final db = await database;
    return db.insert('rooms', room.toMap());
  }

  Future<void> updateRoom(Room room) async {
    final db = await database;
    await db.update('rooms', room.toMap(),
        where: 'id = ?', whereArgs: [room.id]);
  }

  Future<void> deleteRoom(int id) async {
    final db = await database;
    await db.delete('rooms', where: 'id = ?', whereArgs: [id]);
  }

  // ── Points ──

  /// Store a point and return its id.
  Future<int> addPoint(HeatmapPoint point) async {
    final db = await database;
    return db.insert('points', point.toMap());
  }

  Future<void> deletePoint(int id) async {
    final db = await database;
    await db.delete('points', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<HeatmapPoint>> getPoints(String sessionId) async {
    final db = await database;
    final rows = await db.query(
      'points',
      where: 'sessionId = ?',
      whereArgs: [sessionId],
      orderBy: 'timestamp ASC, id ASC',
    );
    return rows.map(HeatmapPoint.fromMap).toList();
  }

  // ── Walls and labels of surveys from before version 1.1 ──

  Future<List<WallSegment>> getWalls(String sessionId) async {
    final db = await database;
    final rows = await db.query('walls',
        where: 'sessionId = ?', whereArgs: [sessionId]);
    return rows.map(WallSegment.fromMap).toList();
  }

  Future<List<RoomLabel>> getLabels(String sessionId) async {
    final db = await database;
    final rows = await db.query('labels',
        where: 'sessionId = ?', whereArgs: [sessionId]);
    return rows.map(RoomLabel.fromMap).toList();
  }
}
