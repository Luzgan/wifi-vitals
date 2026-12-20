import 'dart:async';
import 'dart:ui' show Offset;
import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/features/heatmap/data/heatmap_database.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room_label.dart';
import 'package:wifi_measure/features/heatmap/data/models/wall_segment.dart';
import 'package:wifi_measure/features/heatmap/data/services/position_tracking_service.dart';

/// A position that the test moves by hand.
class FakePosition extends PositionTrackingService {
  final _moves = StreamController<Offset>.broadcast();
  Offset _position = Offset.zero;
  double _walked = 0;
  bool counting = false;
  bool sensorsOn = false;

  void moveTo(double x, double y) {
    if (!counting) return;
    _walked += (Offset(x, y) - _position).distance;
    _position = Offset(x, y);
    _moves.add(_position);
  }

  @override
  Stream<Offset> get positionStream => _moves.stream;
  @override
  Offset get position => _position;
  @override
  double get distanceWalked => _walked;

  @override
  void start() {
    _position = Offset.zero;
    _walked = 0;
    counting = sensorsOn = true;
  }

  @override
  void pause() => counting = false;
  @override
  void resume() => counting = true;
  @override
  void stop() => counting = sensorsOn = false;
}

/// A WiFi connection that the test changes by hand.
class FakeWifi extends WifiInfoService {
  int? rssi = -50;
  int readings = 0;

  /// When set, a reading waits for it.
  Future<void>? gate;

  @override
  Future<WifiInfo?> getCurrentWifiInfo() async {
    readings++;
    await gate;
    final value = rssi;
    return value == null
        ? null
        : WifiInfo(ssid: 'Home', bssid: 'aa:bb', rssi: value, frequency: 5180);
  }
}

/// Keeps surveys in memory, for tests of the screens.
class MemoryDatabase extends HeatmapDatabase {
  final sessions = <String, HeatmapSession>{};
  final points = <HeatmapPoint>[];
  final walls = <WallSegment>[];
  final labels = <RoomLabel>[];

  @override
  Future<void> createSession(HeatmapSession session) async =>
      sessions[session.id] = session;
  @override
  Future<List<HeatmapSession>> getSessions() async => sessions.values.toList();
  @override
  Future<HeatmapSession?> getSession(String id) async => sessions[id];
  @override
  Future<void> deleteSession(String id) async {
    sessions.remove(id);
    points.removeWhere((p) => p.sessionId == id);
  }

  @override
  Future<int> addPoint(HeatmapPoint point) async {
    points.add(point.copyWith(id: points.length + 1));
    return points.length;
  }

  @override
  Future<List<HeatmapPoint>> getPoints(String sessionId) async =>
      points.where((p) => p.sessionId == sessionId).toList();
  @override
  Future<int> addWall(WallSegment wall) async {
    walls.add(wall);
    return walls.length;
  }

  @override
  Future<List<WallSegment>> getWalls(String sessionId) async => [];
  @override
  Future<List<RoomLabel>> getLabels(String sessionId) async => labels.toList();
}
