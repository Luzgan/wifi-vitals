import 'package:material_ui/material_ui.dart';
import '../../data/models/room.dart';
import 'floor_painter.dart' show mapBlue;

/// Ask for a new name. Null when it was canceled, left empty or not changed.
Future<String?> askName(
  BuildContext context, {
  required String title,
  required String current,
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(title: title, current: current),
  );
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty || trimmed == current ? null : trimmed;
}

class _NameDialog extends StatefulWidget {
  final String title;
  final String current;
  const _NameDialog({required this.title, required this.current});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (name) => Navigator.pop(context, name),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _text.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Ask what room [room] is. Null when the user skips it.
Future<String?> askRoomName(
  BuildContext context, {
  required Room room,
  required List<Room> others,
}) async {
  final name = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (_) => _RoomNameSheet(room: room, others: others),
  );
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

const _commonRooms = [
  'Living room',
  'Kitchen',
  'Bedroom',
  'Bathroom',
  'Hall',
  'Office',
];

/// Names to choose from. One that is taken gets a number, because boxes that
/// touch and have the same name become one room.
@visibleForTesting
List<String> suggestedRoomNames(List<Room> others) {
  final taken = {for (final room in others) room.name.toLowerCase()};
  String free(String name) {
    if (!taken.contains(name.toLowerCase())) return name;
    var number = 2;
    while (taken.contains('$name $number'.toLowerCase())) {
      number++;
    }
    return '$name $number';
  }

  return _commonRooms.map(free).toList();
}

class _RoomNameSheet extends StatefulWidget {
  final Room room;
  final List<Room> others;
  const _RoomNameSheet({required this.room, required this.others});

  @override
  State<_RoomNameSheet> createState() => _RoomNameSheetState();
}

class _RoomNameSheetState extends State<_RoomNameSheet> {
  late final _text = TextEditingController(text: widget.room.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neighbors = {
      for (final other in widget.others)
        if (other.name.isNotEmpty && other.touches(widget.room)) other.name,
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Which room is it?',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1A1A2E),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final name in suggestedRoomNames(widget.others))
                  ActionChip(
                    label: Text(name),
                    onPressed: () => Navigator.pop(context, name),
                  ),
              ],
            ),
            if (neighbors.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'Or part of a room next to it, without a wall in between:',
                style: TextStyle(
                  fontSize: 13,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final name in neighbors)
                    ActionChip(
                      avatar: const Icon(Icons.add_rounded, size: 18),
                      label: Text(name),
                      onPressed: () => Navigator.pop(context, name),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(hintText: 'Another name'),
                    onSubmitted: (name) => Navigator.pop(context, name),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(context, _text.text),
                  style: FilledButton.styleFrom(backgroundColor: mapBlue),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
