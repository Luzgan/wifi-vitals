import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/heatmap_database.dart';
import '../data/models/heatmap_session.dart';

final heatmapDatabaseProvider = Provider((ref) => HeatmapDatabase());

/// Whether a survey is on the screen. Nothing else measures meanwhile.
final surveyOpenProvider = StateProvider<bool>((ref) => false);

final heatmapSessionsProvider =
    StateNotifierProvider<HeatmapSessionsNotifier, List<HeatmapSession>>(
        (ref) {
  return HeatmapSessionsNotifier(ref.watch(heatmapDatabaseProvider));
});

class HeatmapSessionsNotifier extends StateNotifier<List<HeatmapSession>> {
  final HeatmapDatabase _db;

  HeatmapSessionsNotifier(this._db) : super([]) {
    load();
  }

  Future<void> load() async {
    final sessions = await _db.getSessions();
    if (mounted) state = sessions;
  }

  Future<void> deleteSession(String id) async {
    await _db.deleteSession(id);
    if (mounted) state = state.where((s) => s.id != id).toList();
  }
}
