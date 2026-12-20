import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'models/heatmap_point.dart';
import 'models/heatmap_session.dart';
import 'models/room_label.dart';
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
      version: 3,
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

  Future<void> createSession(HeatmapSession session) async {
    final db = await database;
    await db.insert('sessions', session.toMap());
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
    await db.delete('walls', where: 'sessionId = ?', whereArgs: [id]);
    await db.delete('labels', where: 'sessionId = ?', whereArgs: [id]);
    await db.delete('points', where: 'sessionId = ?', whereArgs: [id]);
    await db.delete('sessions', where: 'id = ?', whereArgs: [id]);
  }

  // ── Points ──

  /// Store a point and return its id.
  Future<int> addPoint(HeatmapPoint point) async {
    final db = await database;
    return db.insert('points', point.toMap());
  }

  /// Store new positions for points that are already in the database.
  Future<void> updatePointPositions(List<HeatmapPoint> points) async {
    final db = await database;
    final batch = db.batch();
    for (final p in points) {
      final id = p.id;
      if (id == null) {
        throw ArgumentError('This point was never stored, so it has no id');
      }
      batch.update(
        'points',
        {'x': p.x, 'y': p.y},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    await batch.commit(noResult: true);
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

  // ── Walls ──

  Future<int> addWall(WallSegment wall) async {
    final db = await database;
    return db.insert('walls', wall.toMap());
  }

  Future<void> deleteWall(int id) async {
    final db = await database;
    await db.delete('walls', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateWall(int id,
      {double? x1, double? y1, double? x2, double? y2}) async {
    final db = await database;
    final updates = <String, dynamic>{};
    if (x1 != null) updates['x1'] = x1;
    if (y1 != null) updates['y1'] = y1;
    if (x2 != null) updates['x2'] = x2;
    if (y2 != null) updates['y2'] = y2;
    if (updates.isNotEmpty) {
      await db.update('walls', updates, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<List<WallSegment>> getWalls(String sessionId) async {
    final db = await database;
    final rows = await db.query('walls',
        where: 'sessionId = ?', whereArgs: [sessionId]);
    return rows.map(WallSegment.fromMap).toList();
  }

  // ── Labels ──

  Future<int> addLabel(RoomLabel label) async {
    final db = await database;
    return db.insert('labels', label.toMap());
  }

  Future<void> deleteLabel(int id) async {
    final db = await database;
    await db.delete('labels', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateLabel(int id,
      {String? name, double? x, double? y}) async {
    final db = await database;
    final updates = <String, dynamic>{};
    if (name != null) updates['name'] = name;
    if (x != null) updates['x'] = x;
    if (y != null) updates['y'] = y;
    if (updates.isNotEmpty) {
      await db.update('labels', updates, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<List<RoomLabel>> getLabels(String sessionId) async {
    final db = await database;
    final rows = await db.query('labels',
        where: 'sessionId = ?', whereArgs: [sessionId]);
    return rows.map(RoomLabel.fromMap).toList();
  }
}
