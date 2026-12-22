import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../data/models/survey_map.dart';
import '../providers/heatmap_providers.dart';
import 'map_screen.dart';
import 'widgets/floor_painter.dart' show mapInk;
import 'widgets/map_dialogs.dart';
import 'widgets/plan_picture.dart';
import 'widgets/survey_parts.dart';
import 'widgets/survey_texts.dart';

/// All maps, and a button to make a new one.
class MapsTab extends ConsumerWidget {
  const MapsTab({super.key});

  static void _open(BuildContext context, String id, {bool isNew = false}) {
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => MapScreen(mapId: id, isNew: isNew)));
  }

  static Future<void> _newMap(
    BuildContext context,
    WidgetRef ref,
    List<MapEntry> maps,
  ) async {
    final db = ref.read(heatmapDatabaseProvider);
    final name = await askMapName(context,
        taken: [for (final entry in maps) entry.map.name]);
    if (name == null) return;
    final map = SurveyMap(
      id: const Uuid().v4(),
      name: name,
      createdAt: DateTime.now(),
    );
    await db.createMap(map);
    if (context.mounted) _open(context, map.id, isNew: true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maps = ref.watch(mapsProvider).valueOrNull;
    if (maps == null) return const SizedBox.shrink();
    void newMap() => _newMap(context, ref, maps);
    if (maps.isEmpty) return _NoMaps(onNew: newMap);

    return Stack(
      children: [
        Scrollbar(
          child: ListView.builder(
            // The button covers none of the last map.
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
            itemCount: maps.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return const _Title();
              final entry = maps[i - 1];
              return _MapCard(
                entry: entry,
                onTap: () => _open(context, entry.map.id),
                onMore: () async {
                  final deleted = await showMapMenu(context, ref, entry);
                  if (deleted && context.mounted) refreshMaps(ref);
                },
              );
            },
          ),
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: _NewMapButton(onTap: newMap, floating: true),
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(2, 0, 2, 14),
        child: Text(
          'Maps',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: mapInk,
          ),
        ),
      );
}

class _NoMaps extends StatelessWidget {
  final VoidCallback onNew;
  const _NoMaps({required this.onNew});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            children: [
              const Text(
                'Map your home',
                textAlign: TextAlign.center,
                style: sheetTitleStyle,
              ),
              const SizedBox(height: 8),
              const Text(
                'Add your rooms once. After that you can measure the WiFi in '
                'them as often as you like.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, height: 1.45, color: quietInk),
              ),
              const SizedBox(height: 18),
              _NewMapButton(onTap: onNew),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewMapButton extends StatelessWidget {
  final VoidCallback onTap;

  /// Whether it is above the list, with a shadow.
  final bool floating;

  const _NewMapButton({required this.onTap, this.floating = false});

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onTap,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 56)),
        padding: const WidgetStatePropertyAll(
            EdgeInsets.fromLTRB(16, 6, 20, 6)),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        backgroundColor: const WidgetStatePropertyAll(actionBlue),
        foregroundColor: const WidgetStatePropertyAll(Colors.white),
        elevation: WidgetStatePropertyAll(floating ? 5 : 0),
        shadowColor: const WidgetStatePropertyAll(Color(0x9900508C)),
        textStyle: WidgetStatePropertyAll(
            panelButtonText.copyWith(fontSize: 16)),
      ),
      icon: const Icon(Icons.add_rounded, size: 26),
      label: const Text('New map'),
    );
  }
}

/// How often a map was measured, like "3 surveys, the last on 21 Dec 2026".
String _surveysText(BuildContext context, MapEntry entry) {
  final sessions = entry.sessions;
  if (sessions.isEmpty) return 'No surveys yet';
  final at = sessions.first.createdAt;
  final when = isSameDay(at, DateTime.now())
      ? 'today'
      : 'on ${onOneLine(context, dayText(at))}';
  return sessions.length == 1
      ? '1 survey, $when'
      : '${sessions.length} surveys, the last $when';
}

class _MapCard extends StatelessWidget {
  final MapEntry entry;
  final VoidCallback onTap;
  final VoidCallback onMore;

  const _MapCard({
    required this.entry,
    required this.onTap,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WhiteCard(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 0, 12),
          child: Row(
            children: [
              PlanPicture(
                floor: pictureFloor(entry.rooms),
                rooms: entry.rooms,
                oldWalls: entry.oldWalls,
                width: 72,
                height: 72,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.map.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: cardTitleStyle,
                    ),
                    Text(mapSizeText(entry), style: cardTextStyle),
                    Text(_surveysText(context, entry), style: cardTextStyle),
                  ],
                ),
              ),
              IconButton(
                onPressed: onMore,
                tooltip: 'Rename or delete ${entry.map.name}',
                constraints:
                    const BoxConstraints.tightFor(width: 48, height: 56),
                icon: const Icon(Icons.more_vert_rounded,
                    size: 22, color: quietInk),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
