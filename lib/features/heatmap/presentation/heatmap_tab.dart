import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../data/models/heatmap_session.dart';
import '../providers/heatmap_providers.dart';
import 'survey_screen.dart';
import 'widgets/floor_list.dart';
import 'widgets/name_dialogs.dart';
import 'widgets/survey_parts.dart';

/// Show a survey. One that was left empty is not kept.
Future<void> _openSurvey(BuildContext context, WidgetRef ref, String id) async {
  final open = ref.read(surveyOpenProvider.notifier);
  final sessions = ref.read(heatmapSessionsProvider.notifier);
  final db = ref.read(heatmapDatabaseProvider);

  open.state = true;
  await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SurveyScreen(sessionId: id)));
  open.state = false;

  final isEmpty =
      (await db.getRooms(id)).isEmpty && (await db.getPoints(id)).isEmpty;
  if (isEmpty) await db.deleteSession(id);
  await sessions.load();
}

Future<void> _renameSurvey(
  BuildContext context,
  WidgetRef ref,
  HeatmapSession session,
) async {
  final sessions = ref.read(heatmapSessionsProvider.notifier);
  final name = await askName(context,
      title: 'Name of the survey', current: session.name);
  if (name != null) await sessions.renameSession(session.id, name);
}

Future<void> _deleteSurvey(
  BuildContext context,
  WidgetRef ref,
  HeatmapSession session,
) async {
  final sessions = ref.read(heatmapSessionsProvider.notifier);
  final sure = await choose<bool>(
    context,
    title: 'Delete "${session.name}"?',
    text: 'This also deletes its floors, rooms and measurements.',
    options: [('Cancel', false, false), ('Delete', true, true)],
  );
  if (sure == true) await sessions.deleteSession(session.id);
}

Future<void> _newSurvey(BuildContext context, WidgetRef ref) async {
  final now = DateTime.now();
  final session = HeatmapSession(
    id: const Uuid().v4(),
    name: 'Survey ${now.month}/${now.day}',
    createdAt: now,
  );
  await ref.read(heatmapDatabaseProvider).createSession(session);
  if (context.mounted) await _openSurvey(context, ref, session.id);
}

class HeatmapTab extends ConsumerWidget {
  const HeatmapTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(heatmapSessionsProvider);

    return Stack(
      children: [
        if (sessions.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.map_rounded,
                    size: 56,
                    color: const Color(0xFF1A1A2E).withValues(alpha: 0.12),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No surveys yet',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.35),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap + to add your rooms\nand map their WiFi signal',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.3),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
            itemCount: sessions.length,
            itemBuilder: (context, i) {
              final session = sessions[i].session;
              return _SessionCard(
                entry: sessions[i],
                onTap: () => _openSurvey(context, ref, session.id),
                onRename: () => _renameSurvey(context, ref, session),
                onDelete: () => _deleteSurvey(context, ref, session),
              );
            },
          ),

        // FAB
        Positioned(
          right: 20,
          bottom: 20,
          child: GestureDetector(
            onTap: () => _newSurvey(context, ref),
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0099FF), Color(0xFF7C4DFF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0099FF).withValues(alpha: 0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child:
                  const Icon(Icons.add_rounded, color: Colors.white, size: 28),
            ),
          ),
        ),
      ],
    );
  }
}

/// How far a survey is, like "2 floors, 6 of 8 rooms measured".
@visibleForTesting
String surveyProgress(SurveyEntry entry) {
  final (:session, :floors, :rooms, :measuredRooms) = entry;
  if (rooms == 0) {
    // Surveys from before version 1.1 have none.
    return switch (session.pointCount) {
      0 => 'No rooms yet',
      1 => '1 place measured',
      final places => '$places places measured',
    };
  }
  final noun = rooms == 1 ? 'room' : 'rooms';
  return '$floors ${floors == 1 ? 'floor' : 'floors'}, '
      '${measuredRooms == rooms ? '' : '$measuredRooms of '}'
      '$rooms $noun measured';
}

class _SessionCard extends StatelessWidget {
  final SurveyEntry entry;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  const _SessionCard({
    required this.entry,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final session = entry.session;
    final at = session.createdAt;
    String two(int n) => n.toString().padLeft(2, '0');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: const Color(0xFF1A1A2E).withValues(alpha: 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 2, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1A1A2E),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${at.year}-${two(at.month)}-${two(at.day)}\n'
                        '${surveyProgress(entry)}',
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: quietInk,
                        ),
                      ),
                    ],
                  ),
                ),
                MoreMenu(
                  tooltip: 'Change ${session.name}',
                  onRename: onRename,
                  onDelete: onDelete,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
