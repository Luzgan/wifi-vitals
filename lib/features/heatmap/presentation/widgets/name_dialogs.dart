import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/room.dart';
import 'floor_painter.dart' show mapInk;
import 'survey_parts.dart' show actionBlue;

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

/// Names to tap for a room: the common ones, and those of the rooms next to it
/// to become a part of one of them.
class RoomNameChips extends StatelessWidget {
  final Room room;

  /// The other rooms of the floor.
  final List<Room> others;
  final ValueChanged<String> onPicked;

  const RoomNameChips({
    super.key,
    required this.room,
    required this.others,
    required this.onPicked,
  });

  Future<void> _askOther(BuildContext context) async {
    final name =
        await askName(context, title: 'Name of the room', current: room.name);
    if (name != null) onPicked(name);
  }

  @override
  Widget build(BuildContext context) {
    final common = suggestedRoomNames(others);
    final neighbors = {
      for (final other in others)
        if (other.name.isNotEmpty && other.touches(room)) other.name,
    };
    // A name that was typed. "Room 2" is only a stopgap, not a choice.
    final isOwn = room.name.isNotEmpty &&
        !common.contains(room.name) &&
        !neighbors.contains(room.name) &&
        !RegExp(r'^Room \d+$').hasMatch(room.name);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final name in common) _chip(name, name),
        for (final name in neighbors) _chip('Part of $name', name),
        if (isOwn) _chip(room.name, room.name),
        NameChip(
          label: 'Other name',
          selected: false,
          onTap: () => _askOther(context),
        ),
      ],
    );
  }

  Widget _chip(String label, String name) => NameChip(
        label: label,
        selected: room.name == name,
        onTap: () => onPicked(name),
      );
}

/// A name that can be picked with a tap.
class NameChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const NameChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onTap,
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 14, vertical: 6)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          backgroundColor: WidgetStatePropertyAll(
              selected ? const Color(0xFFE0F1FF) : Colors.white),
          foregroundColor: WidgetStatePropertyAll(
              selected ? const Color(0xFF005C99) : mapInk),
          side: WidgetStatePropertyAll(BorderSide(
              color: selected ? actionBlue : const Color(0xFFB9C0CE))),
          textStyle: WidgetStatePropertyAll(TextStyle(
            fontFamily: appFontFamily,
            fontSize: 15,
            height: 1.2,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          )),
        ),
        child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
