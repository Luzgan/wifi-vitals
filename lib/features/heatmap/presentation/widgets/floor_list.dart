import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/heatmap_point.dart';
import '../../data/models/room.dart';
import '../../data/models/survey_floor.dart';
import '../../data/services/floor_plan.dart';
import '../../data/services/survey_guide.dart';
import 'floor_painter.dart';
import 'survey_parts.dart';
import 'survey_texts.dart';

/// What was picked in the list of floors.
sealed class FloorChoice {
  const FloorChoice();
}

class ShowFloor extends FloorChoice {
  final SurveyFloor floor;
  const ShowFloor(this.floor);
}

class RenameFloor extends FloorChoice {
  final SurveyFloor floor;
  const RenameFloor(this.floor);
}

class DeleteFloor extends FloorChoice {
  final SurveyFloor floor;
  const DeleteFloor(this.floor);
}

class AddFloor extends FloorChoice {
  final bool above;
  const AddFloor({required this.above});
}

/// Show all floors, the highest at the top like in a house. Null when nothing
/// was picked.
///
/// With [points], it says how far each floor is. With [canChange], floors can
/// also be added, renamed and deleted.
Future<FloorChoice?> showFloorList(
  BuildContext context, {
  required List<SurveyFloor> floors,
  required int selected,
  required List<Room> boxes,
  List<HeatmapPoint>? points,
  bool canChange = false,
}) {
  return showModalBottomSheet<FloorChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _FloorList(
      floors: floors,
      selected: selected,
      details: {
        for (final floor in floors)
          floor.level: roomsMeasured(
            joinRooms(boxes.where((b) => b.floor == floor.level).toList()),
            points,
          ),
      },
      canChange: canChange,
    ),
  );
}

/// How far a floor is, like "5 rooms, 3 measured", or only "5 rooms" without
/// [points].
@visibleForTesting
String roomsMeasured(List<List<Room>> rooms, List<HeatmapPoint>? points) {
  if (rooms.isEmpty) return 'No rooms yet';
  if (points == null) return roomsText(rooms.length);
  final measured = rooms.where((r) => readingsIn(r, points) > 0).length;
  if (rooms.length == 1) return measured == 1 ? '1 room, measured' : '1 room';
  return '${rooms.length} rooms, '
      '${measured == rooms.length ? 'all' : measured} measured';
}

class _FloorList extends StatefulWidget {
  final List<SurveyFloor> floors;
  final int selected;

  /// By the level of the floor.
  final Map<int, String> details;
  final bool canChange;

  const _FloorList({
    required this.floors,
    required this.selected,
    required this.details,
    required this.canChange,
  });

  @override
  State<_FloorList> createState() => _FloorListState();
}

class _FloorListState extends State<_FloorList> {
  final _scroll = ScrollController();
  final _selectedRow = GlobalKey();

  @override
  void initState() {
    super.initState();
    // With many floors, the one on the screen can be further down.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _selectedRow.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: 0.5);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pick(FloorChoice choice) => Navigator.pop(context, choice);

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: screen.height * 0.85),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                'Floors',
                style: sheetTitleStyle,
              ),
            ),
            Flexible(
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: Column(
                    children: [
                      for (final floor in widget.floors.reversed)
                        _buildRow(floor),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.canChange)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildAdd('Add floor above', above: true),
                      const SizedBox(width: 8),
                      _buildAdd('Add floor below', above: false),
                    ],
                  ),
                ),
              )
            else
              const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(SurveyFloor floor) {
    final selected = floor.level == widget.selected;
    return Material(
      key: selected ? _selectedRow : null,
      color: selected ? const Color(0xFFE5F3FF) : Colors.white,
      child: InkWell(
        onTap: () => _pick(ShowFloor(floor)),
        child: Padding(
          padding: const EdgeInsets.only(left: 20, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        floor.name,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.3,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: mapInk,
                        ),
                      ),
                      Text(
                        widget.details[floor.level]!,
                        style: const TextStyle(fontSize: 13, color: quietInk),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.canChange)
                _MoreMenu(
                  tooltip: 'Change ${floor.name}',
                  onRename: () => _pick(RenameFloor(floor)),
                  onDelete: widget.floors.length < 2
                      ? null
                      : () => _pick(DeleteFloor(floor)),
                )
              else
                const SizedBox(width: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAdd(String label, {required bool above}) => Expanded(
        child: OutlinedButton(
          onPressed: () => _pick(AddFloor(above: above)),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            foregroundColor: mapInk,
            side: const BorderSide(color: Color(0xFFB9C0CE)),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(
              fontFamily: appFontFamily,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      );
}

/// Three dots that open a menu to rename or delete a floor.
class _MoreMenu extends StatelessWidget {
  final String tooltip;
  final VoidCallback onRename;

  /// Null when it cannot be deleted.
  final VoidCallback? onDelete;

  const _MoreMenu({
    required this.tooltip,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VoidCallback>(
      tooltip: tooltip,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      constraints: BoxConstraints(
        minWidth: 160,
        maxWidth: math.max(160, MediaQuery.sizeOf(context).width - 40),
      ),
      icon: const Icon(Icons.more_vert_rounded, size: 22, color: quietInk),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(value: onRename, child: const Text('Rename')),
        if (onDelete != null)
          PopupMenuItem(
            value: onDelete,
            child: const Text('Delete', style: TextStyle(color: takesAwayRed)),
          ),
      ],
    );
  }
}
