import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/services/service_providers.dart';
import '../../../data/services/wifi_info_service.dart';
import '../data/heatmap_database.dart';
import '../data/models/heatmap_point.dart';
import '../data/models/heatmap_session.dart';
import '../data/models/room.dart';
import '../data/models/room_label.dart';
import '../data/models/survey_floor.dart';
import '../data/models/wall_segment.dart';
import '../data/services/spot_reading.dart';
import 'heatmap_providers.dart';

/// The place that is being measured right now.
typedef Measuring = ({double x, double y, Duration elapsed});

class SurveyState {
  final bool loading;

  /// Null while loading, and when the survey does not exist.
  final HeatmapSession? session;

  /// From the lowest to the highest.
  final List<SurveyFloor> floors;

  /// Level of the floor on the screen.
  final int floor;

  /// Everything below is for all floors.
  final List<Room> rooms;
  final List<HeatmapPoint> points;

  /// From surveys made before version 1.1, always on floor 0.
  final List<WallSegment> oldWalls;
  final List<RoomLabel> oldLabels;

  final Measuring? measuring;

  const SurveyState({
    this.loading = true,
    this.session,
    this.floors = const [],
    this.floor = 0,
    this.rooms = const [],
    this.points = const [],
    this.oldWalls = const [],
    this.oldLabels = const [],
    this.measuring,
  });

  SurveyState copyWith({
    HeatmapSession? session,
    List<SurveyFloor>? floors,
    int? floor,
    List<Room>? rooms,
    List<HeatmapPoint>? points,
    Measuring? Function()? measuring,
  }) =>
      SurveyState(
        loading: loading,
        session: session ?? this.session,
        floors: floors ?? this.floors,
        floor: floor ?? this.floor,
        rooms: rooms ?? this.rooms,
        points: points ?? this.points,
        oldWalls: oldWalls,
        oldLabels: oldLabels,
        measuring: measuring == null ? this.measuring : measuring(),
      );

  List<Room> roomsOn(int level) =>
      rooms.where((r) => r.floor == level).toList();
  List<HeatmapPoint> pointsOn(int level) =>
      points.where((p) => p.floor == level).toList();
  List<WallSegment> oldWallsOn(int level) => level == 0 ? oldWalls : const [];
  List<RoomLabel> oldLabelsOn(int level) => level == 0 ? oldLabels : const [];
}

final surveyProvider = StateNotifierProvider.autoDispose
    .family<SurveyController, SurveyState, String>((ref, id) {
  return SurveyController(
    id: id,
    db: ref.watch(heatmapDatabaseProvider),
    wifi: ref.watch(wifiInfoServiceProvider),
  );
});

/// One survey: its floors, rooms and readings. Every change is stored at once.
class SurveyController extends StateNotifier<SurveyState> {
  final String id;
  final HeatmapDatabase db;
  final WifiInfoService wifi;

  /// Goes up whenever measuring starts or stops, so that an older measurement
  /// ends itself.
  int _run = 0;

  SurveyController({required this.id, required this.db, required this.wifi})
      : super(const SurveyState()) {
    _load();
  }

  Future<void> _load() async {
    final session = await db.getSession(id);
    final floors = await db.getFloors(id);
    final rooms = await db.getRooms(id);
    final points = await db.getPoints(id);
    final walls = await db.getWalls(id);
    final labels = await db.getLabels(id);
    if (!mounted) return;
    state = SurveyState(
      loading: false,
      session: session,
      floors: floors,
      floor: floors.any((f) => f.level == 0) || floors.isEmpty
          ? 0
          : floors.first.level,
      rooms: rooms,
      points: points,
      oldWalls: walls,
      oldLabels: labels,
    );
  }

  Future<void> rename(String name) async {
    await db.renameSession(id, name);
    if (mounted) state = state.copyWith(session: state.session!.copyWith(name: name));
  }

  // ── Floors ──

  void showFloor(int level) {
    cancelMeasuring();
    state = state.copyWith(floor: level);
  }

  Future<void> addFloor({required bool above}) async {
    final level =
        above ? state.floors.last.level + 1 : state.floors.first.level - 1;
    final floor = SurveyFloor.named(id, level);
    await db.saveFloor(floor);
    if (!mounted) return;
    cancelMeasuring();
    state = state.copyWith(
      floors: above ? [...state.floors, floor] : [floor, ...state.floors],
      floor: level,
    );
  }

  Future<void> renameFloor(int level, String name) async {
    final floor = SurveyFloor(sessionId: id, level: level, name: name);
    await db.saveFloor(floor);
    if (!mounted) return;
    state = state.copyWith(floors: [
      for (final f in state.floors) f.level == level ? floor : f,
    ]);
  }

  /// Delete a floor with its rooms and readings. The last one stays.
  Future<void> deleteFloor(int level) async {
    if (state.floors.length < 2) return;
    cancelMeasuring();
    await db.deleteFloor(id, level);
    if (!mounted) return;
    final floors = state.floors.where((f) => f.level != level).toList();
    final closest = floors.reduce((a, b) =>
        (a.level - level).abs() <= (b.level - level).abs() ? a : b);
    state = state.copyWith(
      floors: floors,
      floor: closest.level,
      rooms: state.rooms.where((r) => r.floor != level).toList(),
      points: state.points.where((p) => p.floor != level).toList(),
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

  // ── Readings ──

  /// Measure the signal at a place on the current floor.
  ///
  /// Returns the stored reading, or null when it was canceled.
  Future<HeatmapPoint?> measure(double x, double y) async {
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
      sessionId: id,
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
