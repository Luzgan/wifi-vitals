import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/features/heatmap/data/heatmap_database.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/room_label.dart';
import 'package:wifi_measure/features/heatmap/data/models/router_spot.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_map.dart';
import 'package:wifi_measure/features/heatmap/data/models/wall_segment.dart';

/// A WiFi connection that the test changes by hand. Null means no connection.
class FakeWifi extends WifiInfoService {
  int? rssi = -50;
  int readings = 0;

  @override
  Future<WifiInfo?> getCurrentWifiInfo() async {
    readings++;
    final value = rssi;
    return value == null
        ? null
        : WifiInfo(ssid: 'Home', bssid: 'aa:bb', rssi: value, frequency: 5180);
  }
}

/// Keeps maps and surveys in memory, for tests of the screens.
class MemoryDatabase extends HeatmapDatabase {
  final maps = <String, SurveyMap>{};
  final sessions = <String, HeatmapSession>{};
  final floors = <SurveyFloor>[];
  final rooms = <Room>[];
  final points = <HeatmapPoint>[];
  final routers = <RouterSpot>[];
  final walls = <WallSegment>[];
  final labels = <RoomLabel>[];
  int _lastId = 0;

  @override
  Future<void> createMap(SurveyMap map) async {
    maps[map.id] = map;
    floors.add(SurveyFloor.named(map.id, 0));
  }

  @override
  Future<List<SurveyMap>> getMaps() async => maps.values.toList();
  @override
  Future<SurveyMap?> getMap(String id) async => maps[id];
  @override
  Future<void> renameMap(String id, String name) async => maps[id] =
      SurveyMap(id: id, name: name, createdAt: maps[id]!.createdAt);

  @override
  Future<void> deleteMap(String id) async {
    maps.remove(id);
    floors.removeWhere((f) => f.mapId == id);
    rooms.removeWhere((r) => r.mapId == id);
    points.removeWhere((p) => sessions[p.sessionId]?.mapId == id);
    routers.removeWhere((r) => sessions[r.sessionId]?.mapId == id);
    sessions.removeWhere((_, s) => s.mapId == id);
  }

  @override
  Future<void> createSession(
    HeatmapSession session, {
    List<RouterSpot> routers = const [],
  }) async {
    sessions[session.id] = session;
    for (final router in routers) {
      await addRouter(router.copyWith(sessionId: session.id));
    }
  }

  @override
  Future<List<HeatmapSession>> getSessions(String mapId) async => sessions
      .values
      .where((s) => s.mapId == mapId && points.any((p) => p.sessionId == s.id))
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  @override
  Future<HeatmapSession?> getSession(String id) async => sessions[id];

  @override
  Future<void> deleteSession(String id) async {
    sessions.remove(id);
    points.removeWhere((p) => p.sessionId == id);
    routers.removeWhere((r) => r.sessionId == id);
  }

  @override
  Future<List<SurveyFloor>> getFloors(String mapId) async =>
      floors.where((f) => f.mapId == mapId).toList()
        ..sort((a, b) => a.level.compareTo(b.level));
  @override
  Future<void> saveFloor(SurveyFloor floor) async {
    floors.removeWhere(
        (f) => f.mapId == floor.mapId && f.level == floor.level);
    floors.add(floor);
  }

  @override
  Future<bool> isMeasured(String mapId, int level) async => points.any(
      (p) => p.floor == level && sessions[p.sessionId]?.mapId == mapId);

  @override
  Future<void> deleteFloor(String mapId, int level) async {
    floors.removeWhere((f) => f.mapId == mapId && f.level == level);
    rooms.removeWhere((r) => r.mapId == mapId && r.floor == level);
    points.removeWhere(
        (p) => sessions[p.sessionId]?.mapId == mapId && p.floor == level);
    routers.removeWhere(
        (r) => sessions[r.sessionId]?.mapId == mapId && r.floor == level);
  }

  @override
  Future<List<Room>> getRooms(String mapId) async =>
      rooms.where((r) => r.mapId == mapId).toList();
  @override
  Future<int> addRoom(Room room) async {
    rooms.add(room.copyWith(id: ++_lastId));
    return _lastId;
  }

  @override
  Future<void> updateRoom(Room room) async =>
      rooms[rooms.indexWhere((r) => r.id == room.id)] = room;
  @override
  Future<void> deleteRoom(int id) async => rooms.removeWhere((r) => r.id == id);

  @override
  Future<int> addRouter(RouterSpot router) async {
    routers.add(router.copyWith(id: ++_lastId));
    return _lastId;
  }

  @override
  Future<void> updateRouter(RouterSpot router) async =>
      routers[routers.indexWhere((r) => r.id == router.id)] = router;
  @override
  Future<void> deleteRouter(int id) async =>
      routers.removeWhere((r) => r.id == id);
  @override
  Future<List<RouterSpot>> getRouters(String sessionId) async =>
      routers.where((r) => r.sessionId == sessionId).toList();

  @override
  Future<int> addPoint(HeatmapPoint point) async {
    points.add(point.copyWith(id: ++_lastId));
    return _lastId;
  }

  @override
  Future<void> deletePoint(int id) async =>
      points.removeWhere((p) => p.id == id);
  @override
  Future<List<HeatmapPoint>> getPoints(String sessionId) async =>
      points.where((p) => p.sessionId == sessionId).toList();
  @override
  Future<List<WallSegment>> getWalls(String mapId) async =>
      walls.where((w) => w.mapId == mapId).toList();
  @override
  Future<List<RoomLabel>> getLabels(String mapId) async =>
      labels.where((l) => l.mapId == mapId).toList();
}
