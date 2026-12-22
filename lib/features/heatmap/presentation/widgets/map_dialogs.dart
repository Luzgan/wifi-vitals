import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/heatmap_providers.dart';
import 'floor_painter.dart' show mapInk;
import 'name_dialogs.dart';
import 'survey_parts.dart';
import 'survey_texts.dart';

const _sheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
);

const _suggestedNames = ['Home', 'Office', 'Holiday home'];

/// Ask what a new map should be called. Null when it was dismissed.
Future<String?> askMapName(BuildContext context, {required List<String> taken}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: _sheetShape,
    builder: (_) => _NewMapSheet(taken: taken),
  );
}

/// A name that no map has, for one that nobody wanted to name.
@visibleForTesting
String freeMapName(List<String> taken) {
  var number = 1;
  while (taken.contains('Map $number')) {
    number++;
  }
  return 'Map $number';
}

class _NewMapSheet extends StatefulWidget {
  final List<String> taken;
  const _NewMapSheet({required this.taken});

  @override
  State<_NewMapSheet> createState() => _NewMapSheetState();
}

class _NewMapSheetState extends State<_NewMapSheet> {
  final _text = TextEditingController();

  late final _free = [
    for (final name in _suggestedNames)
      if (!widget.taken.any((t) => t.toLowerCase() == name.toLowerCase())) name,
  ];

  /// Null while a name is typed.
  late String? _picked = _free.firstOrNull;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _create() {
    final name = (_picked ?? _text.text).trim();
    Navigator.pop(context, name.isEmpty ? freeMapName(widget.taken) : name);
  }

  @override
  Widget build(BuildContext context) {
    final typing = _picked == null;
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: BarScroll(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('New map', style: sheetTitleStyle),
                    const SizedBox(height: 6),
                    const Text('What should it be called?',
                        style: sheetTextStyle),
                    const SizedBox(height: 12),
                    if (_free.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final name in _free)
                            NameChip(
                              label: name,
                              selected: name == _picked,
                              onTap: () => setState(() => _picked = name),
                            ),
                          NameChip(
                            label: 'Another name',
                            selected: typing,
                            onTap: () => setState(() => _picked = null),
                          ),
                        ],
                      ),
                    if (typing) ...[
                      if (_free.isNotEmpty) const SizedBox(height: 12),
                      TextField(
                        controller: _text,
                        autofocus: true,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          labelText: 'Name of the map',
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onSubmitted: (_) => _create(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              child: PanelButton(
                GuideAction('Create map', _create, main: true),
                height: 52,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _MapAction { rename, delete }

/// The menu of a map, to rename or delete it. Returns whether it was deleted.
Future<bool> showMapMenu(
  BuildContext context,
  WidgetRef ref,
  MapEntry entry,
) async {
  final db = ref.read(heatmapDatabaseProvider);
  final map = entry.map;
  final action = await showModalBottomSheet<_MapAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: _sheetShape,
    builder: (context) => _MapMenu(map.name),
  );
  if (!context.mounted) return false;
  switch (action) {
    case null:
      return false;
    case _MapAction.rename:
      final name = await askName(context,
          title: 'Name of the map', current: map.name);
      if (name == null) return false;
      await db.renameMap(map.id, name);
      if (context.mounted) refreshMaps(ref);
      return false;
    case _MapAction.delete:
      final sure = await choose<bool>(
        context,
        title: 'Delete "${map.name}"?',
        text: switch (entry.sessions.length) {
          0 => 'Its rooms will be gone.',
          1 => 'Its rooms and its survey will be gone.',
          final count => 'Its rooms and all $count surveys will be gone.',
        },
        options: const [
          Choice('Cancel', false),
          Choice('Delete', true, takesAway: true),
        ],
      );
      if (sure != true) return false;
      await db.deleteMap(map.id);
      return true;
  }
}

class _MapMenu extends StatelessWidget {
  final String name;
  const _MapMenu(this.name);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: BarScroll(
        padding: const EdgeInsets.only(top: 18, bottom: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text(
                name,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: sheetTitleStyle,
              ),
            ),
            _row(context, 'Rename', _MapAction.rename, mapInk),
            _row(context, 'Delete map', _MapAction.delete, takesAwayRed),
          ],
        ),
      ),
    );
  }

  Widget _row(
          BuildContext context, String label, _MapAction action, Color color) =>
      InkWell(
        onTap: () => Navigator.pop(context, action),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ),
      );
}

/// What a map has, like "2 floors, 7 rooms".
String mapSizeText(MapEntry entry) {
  final rooms = entry.roomCount;
  return rooms == 0
      ? 'No rooms yet'
      : '${floorsText(entry.floors.length)}, ${roomsText(rooms)}';
}
