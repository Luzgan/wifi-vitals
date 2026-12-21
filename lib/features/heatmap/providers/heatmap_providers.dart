import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/heatmap_database.dart';
import '../data/models/heatmap_session.dart';
import '../data/services/survey_guide.dart';

final heatmapDatabaseProvider = Provider((ref) => HeatmapDatabase());

/// Whether a survey is on the screen. Nothing else measures meanwhile.
final surveyOpenProvider = StateProvider<bool>((ref) => false);

/// A survey in the list, and how far it is.
typedef SurveyEntry = ({
  HeatmapSession session,
  int floors,
  int rooms,
  int measuredRooms,
});

final heatmapSessionsProvider =
    StateNotifierProvider<HeatmapSessionsNotifier, List<SurveyEntry>>((ref) {
  return HeatmapSessionsNotifier(ref.watch(heatmapDatabaseProvider));
});

class HeatmapSessionsNotifier extends StateNotifier<List<SurveyEntry>> {
  final HeatmapDatabase _db;

  HeatmapSessionsNotifier(this._db) : super([]) {
    load();
  }

  Future<void> load() async {
    final sessions = await _db.getSessions();
    final entries = await Future.wait(sessions.map(_entryOf));
    if (mounted) state = entries;
  }

  Future<SurveyEntry> _entryOf(HeatmapSession session) async {
    final floors = await _db.getFloors(session.id);
    final result = SurveyResult.of(
      floors: floors,
      boxes: await _db.getRooms(session.id),
      points: await _db.getPoints(session.id),
    );
    return (
      session: session,
      floors: floors.length,
      rooms: result.rooms,
      measuredRooms: result.rooms - result.missing.length,
    );
  }

  Future<void> renameSession(String id, String name) async {
    await _db.renameSession(id, name);
    await load();
  }

  Future<void> deleteSession(String id) async {
    await _db.deleteSession(id);
    if (mounted) state = state.where((e) => e.session.id != id).toList();
  }
}
