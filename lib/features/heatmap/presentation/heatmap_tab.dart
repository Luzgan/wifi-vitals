import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/heatmap_providers.dart';
import 'recording_screen.dart';
import 'session_detail_screen.dart';
import 'step_calibration_sheet.dart';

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
                    'Tap + to walk around your home\nand map your WiFi signal',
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
              final session = sessions[i];
              return _SessionCard(
                session: session,
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        SessionDetailScreen(sessionId: session.id),
                  ));
                },
                onDelete: () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Delete survey?'),
                      content: Text(
                          'This will permanently delete "${session.name}" and all its measurement data.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel')),
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete',
                                style:
                                    TextStyle(color: Color(0xFFFF5252)))),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    ref
                        .read(heatmapSessionsProvider.notifier)
                        .deleteSession(session.id);
                  }
                },
              );
            },
          ),

        // Calibrate button (top-right)
        Positioned(
          right: 20,
          bottom: 84,
          child: GestureDetector(
            onTap: () => showStepCalibrationSheet(context),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.08),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                Icons.straighten_rounded,
                size: 20,
                color: const Color(0xFF1A1A2E).withValues(alpha: 0.45),
              ),
            ),
          ),
        ),

        // FAB
        Positioned(
          right: 20,
          bottom: 20,
          child: GestureDetector(
            onTap: () async {
              final calibrated = await hasCalibrated();
              if (!calibrated) {
                if (!context.mounted) return;
                final result = await showStepCalibrationSheet(context);
                if (result == null) return; // user dismissed without calibrating
              }
              if (!context.mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const RecordingScreen()),
              );
            },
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

class _SessionCard extends StatelessWidget {
  final dynamic session;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _SessionCard({
    required this.session,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final date = session.createdAt as DateTime;
    final dateStr =
        '${date.month}/${date.day}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFF1A1A2E).withValues(alpha: 0.06),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF0099FF).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.route_rounded,
                  size: 20, color: Color(0xFF0099FF)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    session.name as String,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A1A2E),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$dateStr · ${session.pointCount} points',
                    style: TextStyle(
                      fontSize: 11,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.4),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onDelete,
              tooltip: 'Delete survey',
              icon: Icon(Icons.delete_outline_rounded,
                  size: 20,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.4)),
            ),
          ],
        ),
      ),
    );
  }
}
