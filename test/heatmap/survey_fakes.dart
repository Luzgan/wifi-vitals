import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/features/heatmap/data/heatmap_database.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/room_label.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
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

/// Keeps surveys in memory, for tests of the screens.
class MemoryDatabase extends HeatmapDatabase {
  final sessions = <String, HeatmapSession>{};
  final floors = <SurveyFloor>[];
  final rooms = <Room>[];
  final points = <HeatmapPoint>[];
  final walls = <WallSegment>[];
  final labels = <RoomLabel>[];
  int _lastId = 0;

  @override
  Future<void> createSession(HeatmapSession session) async {
    sessions[session.id] = session;
    floors.add(SurveyFloor.named(session.id, 0));
  }

  @override
  Future<List<HeatmapSession>> getSessions() async => [
        for (final session in sessions.values)
          session.copyWith(
              pointCount:
                  points.where((p) => p.sessionId == session.id).length),
      ];
  @override
  Future<HeatmapSession?> getSession(String id) async => sessions[id];
  @override
  Future<void> renameSession(String id, String newName) async =>
      sessions[id] = sessions[id]!.copyWith(name: newName);

  @override
  Future<void> deleteSession(String id) async {
    sessions.remove(id);
    floors.removeWhere((f) => f.sessionId == id);
    rooms.removeWhere((r) => r.sessionId == id);
    points.removeWhere((p) => p.sessionId == id);
  }

  @override
  Future<List<SurveyFloor>> getFloors(String sessionId) async =>
      floors.where((f) => f.sessionId == sessionId).toList()
        ..sort((a, b) => a.level.compareTo(b.level));
  @override
  Future<void> saveFloor(SurveyFloor floor) async {
    floors.removeWhere(
        (f) => f.sessionId == floor.sessionId && f.level == floor.level);
    floors.add(floor);
  }

  @override
  Future<void> deleteFloor(String sessionId, int level) async {
    floors.removeWhere((f) => f.sessionId == sessionId && f.level == level);
    rooms.removeWhere((r) => r.sessionId == sessionId && r.floor == level);
    points.removeWhere((p) => p.sessionId == sessionId && p.floor == level);
  }

  @override
  Future<List<Room>> getRooms(String sessionId) async =>
      rooms.where((r) => r.sessionId == sessionId).toList();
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
  Future<List<WallSegment>> getWalls(String sessionId) async => walls.toList();
  @override
  Future<List<RoomLabel>> getLabels(String sessionId) async => labels.toList();
}
