import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'models/heatmap_point.dart';
import 'models/heatmap_session.dart';
import 'models/room.dart';
import 'models/room_label.dart';
import 'models/router_spot.dart';
import 'models/survey_floor.dart';
import 'models/survey_map.dart';
import 'models/wall_segment.dart';

/// Maps with their floors and rooms, and surveys with their readings and
/// routers.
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
      version: 6,
      onCreate: (db, version) async {
        for (final table in _tables.keys) {
          await _createTable(db, table);
        }
        await db.execute(_pointsIndex);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 3) {
          await db.execute(
              'ALTER TABLE points ADD COLUMN connected INTEGER NOT NULL DEFAULT 1');
        }
        if (oldVersion < 4) {
          // Older surveys had one floor. Floor numbers in their readings came
          // from air pressure and mean nothing.
          await db.update('points', {'floor': 0});
        }
        if (oldVersion < 5) {
          await _splitSurveys(db, oldVersion);
        } else if (oldVersion < 6) {
          await db.execute('ALTER TABLE sessions '
              'ADD COLUMN knowsRouters INTEGER NOT NULL DEFAULT 0');
        }
        if (oldVersion < 6) await _createTable(db, 'routers');
      },
    );
  }

  /// Until version 4, a survey had a name and a plan of its own. Each becomes
  /// a map with the same id, and with one survey if something was measured.
  Future<void> _splitSurveys(Database db, int oldVersion) async {
    await _createTable(db, 'maps');
    await db.execute('INSERT INTO maps (id, name, createdAt) '
        'SELECT id, name, createdAt FROM sessions');

    await _createTable(db, 'sessions', as: 'new_sessions');
    await db.execute('INSERT INTO new_sessions (id, mapId, createdAt) '
        'SELECT id, id, createdAt FROM sessions '
        'WHERE id IN (SELECT sessionId FROM points)');
    await _replaceTable(db, 'sessions');

    // The version in which each of these came.
    for (final (table, since) in [
      ('walls', 2),
      ('labels', 2),
      ('floors', 4),
      ('rooms', 4),
    ]) {
      if (oldVersion < since) {
        await _createTable(db, table);
        continue;
      }
      await _createTable(db, table, as: 'new_$table');
      final columns = [
        for (final column in await db.rawQuery('PRAGMA table_info($table)'))
          if (column['name'] != 'sessionId') column['name'],
      ].join(', ');
      await db.execute('INSERT INTO new_$table (mapId, $columns) '
          'SELECT sessionId, $columns FROM $table');
      await _replaceTable(db, table);
    }

    if (oldVersion < 4) {
      for (final map in await db.query('maps', columns: ['id'])) {
        await db.insert(
            'floors', SurveyFloor.named(map['id'] as String, 0).toMap());
      }
    }
  }

  Future<void> _createTable(Database db, String table, {String? as}) =>
      db.execute('CREATE TABLE ${as ?? table} (${_tables[table]})');

  /// Put new_[table] in the place of [table].
  Future<void> _replaceTable(Database db, String table) async {
    await db.execute('DROP TABLE $table');
    await db.execute('ALTER TABLE new_$table RENAME TO $table');
  }

  static const _tables = {
    'maps': '''
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      createdAt TEXT NOT NULL
    ''',
    'floors': '''
      mapId TEXT NOT NULL,
      level INTEGER NOT NULL,
      name TEXT NOT NULL,
      PRIMARY KEY (mapId, level),
      FOREIGN KEY (mapId) REFERENCES maps(id) ON DELETE CASCADE
    ''',
    'rooms': '''
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      mapId TEXT NOT NULL,
      floor INTEGER NOT NULL,
      name TEXT NOT NULL,
      x REAL NOT NULL,
      y REAL NOT NULL,
      width REAL NOT NULL,
      height REAL NOT NULL,
      FOREIGN KEY (mapId) REFERENCES maps(id) ON DELETE CASCADE
    ''',
    // Drawn before version 1.1, when there were no rooms.
    'walls': '''
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      mapId TEXT NOT NULL,
      x1 REAL NOT NULL,
      y1 REAL NOT NULL,
      x2 REAL NOT NULL,
      y2 REAL NOT NULL,
      FOREIGN KEY (mapId) REFERENCES maps(id) ON DELETE CASCADE
    ''',
    'labels': '''
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      mapId TEXT NOT NULL,
      x REAL NOT NULL,
      y REAL NOT NULL,
      name TEXT NOT NULL,
      FOREIGN KEY (mapId) REFERENCES maps(id) ON DELETE CASCADE
    ''',
    'sessions': '''
      id TEXT PRIMARY KEY,
      mapId TEXT NOT NULL,
      createdAt TEXT NOT NULL,
      knowsRouters INTEGER NOT NULL DEFAULT 0,
      FOREIGN KEY (mapId) REFERENCES maps(id) ON DELETE CASCADE
    ''',
    'points': '''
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
    ''',
    'routers': '''
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sessionId TEXT NOT NULL,
      floor INTEGER NOT NULL,
      x REAL NOT NULL,
      y REAL NOT NULL,
      FOREIGN KEY (sessionId) REFERENCES sessions(id) ON DELETE CASCADE
    ''',
  };

  static const _pointsIndex =
      'CREATE INDEX idx_points_session ON points(sessionId)';

  // ── Maps ──

  /// Store a new map with its first, empty floor.
  Future<void> createMap(SurveyMap map) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('maps', map.toMap());
      await txn.insert('floors', SurveyFloor.named(map.id, 0).toMap());
    });
  }

  /// The newest first.
  Future<List<SurveyMap>> getMaps() async {
    final db = await database;
    final rows = await db.query('maps', orderBy: 'createdAt DESC, id ASC');
    return rows.map(SurveyMap.fromMap).toList();
  }

  Future<SurveyMap?> getMap(String id) async {
    final db = await database;
    final rows = await db.query('maps', where: 'id = ?', whereArgs: [id]);
    return rows.map(SurveyMap.fromMap).firstOrNull;
  }

  Future<void> renameMap(String id, String name) async {
    final db = await database;
    await db.update('maps', {'name': name}, where: 'id = ?', whereArgs: [id]);
  }

  /// Delete a map with its surveys and everything else that belongs to it.
  Future<void> deleteMap(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in ['points', 'routers']) {
        await txn.delete(table,
            where: 'sessionId IN (SELECT id FROM sessions WHERE mapId = ?)',
            whereArgs: [id]);
      }
      for (final table in ['sessions', 'floors', 'rooms', 'walls', 'labels']) {
        await txn.delete(table, where: 'mapId = ?', whereArgs: [id]);
      }
      await txn.delete('maps', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ── Floors ──

  /// The floors of a map, from the lowest to the highest.
  Future<List<SurveyFloor>> getFloors(String mapId) async {
    final db = await database;
    final rows = await db.query('floors',
        where: 'mapId = ?', whereArgs: [mapId], orderBy: 'level ASC');
    return rows.map(SurveyFloor.fromMap).toList();
  }

  /// Add a floor, or rename the one with the same level.
  Future<void> saveFloor(SurveyFloor floor) async {
    final db = await database;
    await db.insert('floors', floor.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Whether any survey has a reading on a floor.
  Future<bool> isMeasured(String mapId, int level) async {
    final db = await database;
    final rows = await db.query('points',
        columns: ['id'],
        where: 'floor = ? '
            'AND sessionId IN (SELECT id FROM sessions WHERE mapId = ?)',
        whereArgs: [level, mapId],
        limit: 1);
    return rows.isNotEmpty;
  }

  /// Delete a floor with its rooms, and with the readings and routers that
  /// surveys have on it. A survey without any reading left goes too.
  Future<void> deleteFloor(String mapId, int level) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in ['points', 'routers']) {
        await txn.delete(table,
            where: 'floor = ? '
                'AND sessionId IN (SELECT id FROM sessions WHERE mapId = ?)',
            whereArgs: [level, mapId]);
      }
      await txn.delete('sessions',
          where: 'mapId = ? AND id NOT IN (SELECT sessionId FROM points)',
          whereArgs: [mapId]);
      await txn.delete('routers',
          where: 'sessionId NOT IN (SELECT id FROM sessions)');
      await txn.delete('rooms',
          where: 'mapId = ? AND floor = ?', whereArgs: [mapId, level]);
      await txn.delete('floors',
          where: 'mapId = ? AND level = ?', whereArgs: [mapId, level]);
    });
  }

  // ── Rooms ──

  Future<List<Room>> getRooms(String mapId) async {
    final db = await database;
    final rows = await db.query('rooms',
        where: 'mapId = ?', whereArgs: [mapId], orderBy: 'id ASC');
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

  // ── Walls and names from before version 1.1 ──

  Future<List<WallSegment>> getWalls(String mapId) async {
    final db = await database;
    final rows =
        await db.query('walls', where: 'mapId = ?', whereArgs: [mapId]);
    return rows.map(WallSegment.fromMap).toList();
  }

  Future<List<RoomLabel>> getLabels(String mapId) async {
    final db = await database;
    final rows =
        await db.query('labels', where: 'mapId = ?', whereArgs: [mapId]);
    return rows.map(RoomLabel.fromMap).toList();
  }

  // ── Surveys ──

  /// Store a new survey, with [routers] where they stood in another one.
  Future<void> createSession(
    HeatmapSession session, {
    List<RouterSpot> routers = const [],
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('sessions', session.toMap());
      for (final router in routers) {
        await txn.insert(
            'routers', router.copyWith(sessionId: session.id).toMap());
      }
    });
  }

  /// The surveys of a map, the newest first. One in which nothing was measured
  /// is left out.
  Future<List<HeatmapSession>> getSessions(String mapId) async {
    final db = await database;
    final rows = await db.query('sessions',
        where: 'mapId = ? AND id IN (SELECT sessionId FROM points)',
        whereArgs: [mapId],
        orderBy: 'createdAt DESC, id ASC');
    return rows.map(HeatmapSession.fromMap).toList();
  }

  Future<HeatmapSession?> getSession(String id) async {
    final db = await database;
    final rows = await db.query('sessions', where: 'id = ?', whereArgs: [id]);
    return rows.map(HeatmapSession.fromMap).firstOrNull;
  }

  /// Delete a survey with its readings and routers. The map stays.
  Future<void> deleteSession(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in ['points', 'routers']) {
        await txn.delete(table, where: 'sessionId = ?', whereArgs: [id]);
      }
      await txn.delete('sessions', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ── Routers ──

  /// Store a router and return its id.
  Future<int> addRouter(RouterSpot router) async {
    final db = await database;
    return db.insert('routers', router.toMap());
  }

  Future<void> updateRouter(RouterSpot router) async {
    final db = await database;
    await db.update('routers', router.toMap(),
        where: 'id = ?', whereArgs: [router.id]);
  }

  Future<void> deleteRouter(int id) async {
    final db = await database;
    await db.delete('routers', where: 'id = ?', whereArgs: [id]);
  }

  /// The routers of a survey, in the order they were placed.
  Future<List<RouterSpot>> getRouters(String sessionId) async {
    final db = await database;
    final rows = await db.query('routers',
        where: 'sessionId = ?', whereArgs: [sessionId], orderBy: 'id ASC');
    return rows.map(RouterSpot.fromMap).toList();
  }

  // ── Readings ──

  /// Store a reading and return its id.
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
}
