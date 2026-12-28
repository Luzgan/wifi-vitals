import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/services/service_providers.dart';
import '../../../data/services/wifi_info_service.dart';
import '../data/heatmap_database.dart';
import '../data/models/heatmap_point.dart';
import '../data/models/heatmap_session.dart';
import '../data/models/room.dart';
import '../data/models/room_label.dart';
import '../data/models/router_spot.dart';
import '../data/models/survey_floor.dart';
import '../data/models/survey_map.dart';
import '../data/models/wall_segment.dart';
import '../data/services/spot_reading.dart';
import 'heatmap_providers.dart';

/// The place that is being measured right now.
typedef Measuring = ({double x, double y, Duration elapsed});

class SurveyState {
  final bool loading;

  /// Null while loading, and when the map does not exist.
  final SurveyMap? map;

  /// Null while the rooms of the map are changed.
  final HeatmapSession? session;

  /// From the lowest to the highest.
  final List<SurveyFloor> floors;

  /// Level of the floor on the screen.
  final int floor;

  /// Everything below is for all floors.
  final List<Room> rooms;
  final List<HeatmapPoint> points;
  final List<RouterSpot> routers;

  /// From maps made before version 1.1, always on floor 0.
  final List<WallSegment> oldWalls;
  final List<RoomLabel> oldLabels;

  final Measuring? measuring;

  const SurveyState({
    this.loading = true,
    this.map,
    this.session,
    this.floors = const [],
    this.floor = 0,
    this.rooms = const [],
    this.points = const [],
    this.routers = const [],
    this.oldWalls = const [],
    this.oldLabels = const [],
    this.measuring,
  });

  SurveyState copyWith({
    List<SurveyFloor>? floors,
    int? floor,
    List<Room>? rooms,
    List<HeatmapPoint>? points,
    List<RouterSpot>? routers,
    Measuring? Function()? measuring,
  }) =>
      SurveyState(
        loading: loading,
        map: map,
        session: session,
        floors: floors ?? this.floors,
        floor: floor ?? this.floor,
        rooms: rooms ?? this.rooms,
        points: points ?? this.points,
        routers: routers ?? this.routers,
        oldWalls: oldWalls,
        oldLabels: oldLabels,
        measuring: measuring == null ? this.measuring : measuring(),
      );

  List<Room> roomsOn(int level) =>
      rooms.where((r) => r.floor == level).toList();
  List<HeatmapPoint> pointsOn(int level) =>
      points.where((p) => p.floor == level).toList();
  List<RouterSpot> routersOn(int level) =>
      routers.where((r) => r.floor == level).toList();
  List<WallSegment> oldWallsOn(int level) => level == 0 ? oldWalls : const [];
  List<RoomLabel> oldLabelsOn(int level) => level == 0 ? oldLabels : const [];
}

/// What is on the screen: a survey of a map, or without one the map itself, to
/// change its rooms.
typedef OpenPlan = ({String mapId, String? sessionId});

final surveyProvider = StateNotifierProvider.autoDispose
    .family<SurveyController, SurveyState, OpenPlan>((ref, plan) {
  return SurveyController(
    plan: plan,
    db: ref.watch(heatmapDatabaseProvider),
    wifi: ref.watch(wifiInfoServiceProvider),
  );
});

/// The floors and rooms of a map, and what belongs to one of its surveys.
/// Every change is stored at once.
class SurveyController extends StateNotifier<SurveyState> {
  final OpenPlan plan;
  final HeatmapDatabase db;
  final WifiInfoService wifi;

  /// Goes up whenever measuring starts or stops, so that an older measurement
  /// ends itself.
  int _run = 0;

  SurveyController({
    required this.plan,
    required this.db,
    required this.wifi,
  }) : super(const SurveyState()) {
    _load();
  }

  Future<void> _load() async {
    final (:mapId, :sessionId) = plan;
    final map = await db.getMap(mapId);
    final session = sessionId == null ? null : await db.getSession(sessionId);
    final floors = await db.getFloors(mapId);
    final rooms = await db.getRooms(mapId);
    final points = sessionId == null
        ? const <HeatmapPoint>[]
        : await db.getPoints(sessionId);
    final routers = sessionId == null
        ? const <RouterSpot>[]
        : await db.getRouters(sessionId);
    final walls = await db.getWalls(mapId);
    final labels = await db.getLabels(mapId);
    if (!mounted) return;
    state = SurveyState(
      loading: false,
      map: map,
      session: session,
      floors: floors,
      floor: _firstFloor(floors, rooms),
      rooms: rooms,
      points: points,
      routers: routers,
      oldWalls: walls,
      oldLabels: labels,
    );
  }

  /// The ground floor, unless there is nothing to measure on it.
  int _firstFloor(List<SurveyFloor> floors, List<Room> rooms) {
    final useful = floors.where((f) =>
        plan.sessionId == null ||
        rooms.isEmpty ||
        rooms.any((r) => r.floor == f.level));
    if (useful.isEmpty) return 0;
    return useful
        .map((f) => f.level)
        .reduce((a, b) => b.abs() < a.abs() ? b : a);
  }

  // ── Floors ──

  void showFloor(int level) {
    cancelMeasuring();
    state = state.copyWith(floor: level);
  }

  Future<void> addFloor({required bool above}) async {
    final level =
        above ? state.floors.last.level + 1 : state.floors.first.level - 1;
    final floor = SurveyFloor.named(plan.mapId, level);
    await db.saveFloor(floor);
    if (!mounted) return;
    cancelMeasuring();
    state = state.copyWith(
      floors: above ? [...state.floors, floor] : [floor, ...state.floors],
      floor: level,
    );
  }

  Future<void> renameFloor(int level, String name) async {
    final floor = SurveyFloor(mapId: plan.mapId, level: level, name: name);
    await db.saveFloor(floor);
    if (!mounted) return;
    state = state.copyWith(floors: [
      for (final f in state.floors) f.level == level ? floor : f,
    ]);
  }

  /// Delete a floor with its rooms, and what all surveys have there. The last
  /// one stays.
  Future<void> deleteFloor(int level) async {
    if (state.floors.length < 2) return;
    cancelMeasuring();
    await db.deleteFloor(plan.mapId, level);
    if (!mounted) return;
    final floors = state.floors.where((f) => f.level != level).toList();
    final closest = floors.reduce((a, b) =>
        (a.level - level).abs() <= (b.level - level).abs() ? a : b);
    state = state.copyWith(
      floors: floors,
      floor: closest.level,
      rooms: state.rooms.where((r) => r.floor != level).toList(),
      points: state.points.where((p) => p.floor != level).toList(),
      routers: state.routers.where((r) => r.floor != level).toList(),
    );
  }

  // ── Rooms ──

  /// Store a new room and return it with its id.
  Future<Room> addRoom(Room room) async {
    final stored = room.copyWith(id: await db.addRoom(room));
    if (mounted) state = state.copyWith(rooms: [...state.rooms, stored]);
    return stored;
  }

  Future<void> updateRoom(Room room) async {
    // Shown before it is stored, so that a moved room does not jump back.
    state = state.copyWith(rooms: [
      for (final r in state.rooms) r.id == room.id ? room : r,
    ]);
    await db.updateRoom(room);
  }

  Future<void> deleteRoom(int roomId) async {
    state = state.copyWith(
        rooms: state.rooms.where((r) => r.id != roomId).toList());
    await db.deleteRoom(roomId);
  }

  // ── Routers ──

  /// Store a router on the current floor and return it with its id.
  Future<RouterSpot> addRouter(double x, double y) async {
    final router = RouterSpot(
        sessionId: plan.sessionId!, floor: state.floor, x: x, y: y);
    final stored = router.copyWith(id: await db.addRouter(router));
    if (mounted) state = state.copyWith(routers: [...state.routers, stored]);
    return stored;
  }

  Future<void> moveRouter(RouterSpot router) async {
    // Shown before it is stored, so that it does not jump back.
    state = state.copyWith(routers: [
      for (final r in state.routers) r.id == router.id ? router : r,
    ]);
    await db.updateRouter(router);
  }

  Future<void> deleteRouter(int routerId) async {
    state = state.copyWith(
        routers: state.routers.where((r) => r.id != routerId).toList());
    await db.deleteRouter(routerId);
  }

  // ── Readings ──

  /// Measure the signal at a place on the current floor.
  ///
  /// Returns the stored reading, or null when it was canceled.
  Future<HeatmapPoint?> measure(double x, double y) async {
    final sessionId = plan.sessionId!;
    final run = ++_run;
    final floor = state.floor;
    final readings = <WifiInfo?>[];

    var elapsed = Duration.zero;
    while (true) {
      state = state.copyWith(measuring: () => (x: x, y: y, elapsed: elapsed));
      if (elapsed >= SpotReading.wait) {
        final reading = await wifi.getCurrentWifiInfo();
        if (!_isCurrent(run)) return null;
        readings.add(reading);
      }
      if (elapsed >= SpotReading.total) break;
      await Future<void>.delayed(SpotReading.interval);
      if (!_isCurrent(run)) return null;
      elapsed += SpotReading.interval;
    }

    final point = SpotReading.average(
      readings,
      sessionId: sessionId,
      floor: floor,
      x: x,
      y: y,
      timestamp: DateTime.now(),
    );
    final stored = point.copyWith(id: await db.addPoint(point));
    if (!mounted) return null;
    state = state.copyWith(
      points: [...state.points, stored],
      measuring: _isCurrent(run) ? () => null : null,
    );
    return stored;
  }

  bool _isCurrent(int run) => run == _run && mounted;

  void cancelMeasuring() {
    _run++;
    if (state.measuring != null) state = state.copyWith(measuring: () => null);
  }

  Future<void> deletePoint(int pointId) async {
    state = state.copyWith(
        points: state.points.where((p) => p.id != pointId).toList());
    await db.deletePoint(pointId);
  }

  @override
  void dispose() {
    _run++;
    super.dispose();
  }
}
