import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/heatmap_database.dart';
import '../data/models/heatmap_point.dart';
import '../data/models/heatmap_session.dart';
import '../data/models/room.dart';
import '../data/models/survey_floor.dart';
import '../data/models/survey_map.dart';
import '../data/models/wall_segment.dart';
import '../data/services/floor_plan.dart';
import '../data/services/survey_guide.dart';

final heatmapDatabaseProvider = Provider((ref) => HeatmapDatabase());

/// Whether a survey is on the screen. Nothing else measures meanwhile.
final surveyOpenProvider = StateProvider<bool>((ref) => false);

/// A survey and what it found out.
typedef SurveyEntry = ({
  HeatmapSession session,
  List<HeatmapPoint> points,
  SurveyResult result,
});

/// A map with everything that belongs to it.
class MapEntry {
  final SurveyMap map;

  /// From the lowest to the highest.
  final List<SurveyFloor> floors;
  final List<Room> rooms;

  /// From maps made before version 1.1.
  final List<WallSegment> oldWalls;

  /// The newest first.
  final List<HeatmapSession> sessions;

  const MapEntry({
    required this.map,
    required this.floors,
    required this.rooms,
    required this.oldWalls,
    required this.sessions,
  });

  /// Boxes that are parts of one room count once.
  int get roomCount => {for (final room in rooms) room.floor}
      .map((floor) =>
          joinRooms(rooms.where((r) => r.floor == floor).toList()).length)
      .fold(0, (sum, count) => sum + count);

  /// Whether there is anything to measure in.
  bool get hasPlan => rooms.isNotEmpty || oldWalls.isNotEmpty;
}

/// All maps, the newest first.
final mapsProvider = FutureProvider<List<MapEntry>>((ref) async {
  final db = ref.watch(heatmapDatabaseProvider);
  final maps = await db.getMaps();
  return Future.wait(maps.map((map) => _entryOf(db, map)));
});

/// One map. Null when it does not exist.
final mapProvider =
    FutureProvider.autoDispose.family<MapEntry?, String>((ref, id) async {
  final db = ref.watch(heatmapDatabaseProvider);
  final map = await db.getMap(id);
  return map == null ? null : _entryOf(db, map);
});

/// The surveys of a map, the newest first.
final surveysProvider = FutureProvider.autoDispose
    .family<List<SurveyEntry>, String>((ref, mapId) async {
  final db = ref.watch(heatmapDatabaseProvider);
  final entry = await ref.watch(mapProvider(mapId).future);
  if (entry == null) return const [];
  return Future.wait(entry.sessions.map((session) async {
    final points = await db.getPoints(session.id);
    return (
      session: session,
      points: points,
      result: SurveyResult.of(
        floors: entry.floors,
        boxes: entry.rooms,
        points: points,
      ),
    );
  }));
});

Future<MapEntry> _entryOf(HeatmapDatabase db, SurveyMap map) async => MapEntry(
      map: map,
      floors: await db.getFloors(map.id),
      rooms: await db.getRooms(map.id),
      oldWalls: await db.getWalls(map.id),
      sessions: await db.getSessions(map.id),
    );

/// Read all maps again after something was changed.
void refreshMaps(WidgetRef ref) {
  ref.invalidate(mapsProvider);
  ref.invalidate(mapProvider);
}
