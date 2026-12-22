import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/models/room.dart';
import '../../data/services/free_places.dart';
import 'floor_painter.dart';
import 'map_view.dart';
import 'survey_parts.dart';

/// How far a + is from its wall, in pixels.
const _fromWall = 25.0;

/// Two + are never closer than this, so that a finger hits only one.
const _apart = 44.0;

/// The space around the plan that the + need, in pixels.
const plusMargin = 50.0;

/// Where on the canvas a + goes, for every free place that has space for one.
List<(Offset, FreePlace)> placePlusButtons(
  List<Room> rooms,
  MapView view,
  Size size,
) {
  final screen = (Offset.zero & size).deflate(20);
  final walls = [for (final room in rooms) roomRect(view, room).inflate(14)];
  final kept = <(Offset, FreePlace)>[];
  for (final place in freePlaces(rooms, clear: 46 / view.scale)) {
    final wall = place.onWall;
    final at = view.toCanvas(wall.x, wall.y) +
        switch (place.side) {
          WallSide.right => const Offset(_fromWall, 0),
          WallSide.left => const Offset(-_fromWall, 0),
          WallSide.above => const Offset(0, -_fromWall),
          WallSide.below => const Offset(0, _fromWall),
        };
    if (!screen.contains(at)) continue;
    if (walls.any((wall) => wall.contains(at))) continue;
    if (kept.any((other) => (other.$1 - at).distance < _apart)) continue;
    kept.add((at, place));
  }
  return kept;
}

/// The + at every free wall.
class PlusButtons extends StatelessWidget {
  final List<Room> rooms;
  final MapView view;
  final Size size;
  final ValueChanged<FreePlace> onAdd;

  const PlusButtons({
    super.key,
    required this.rooms,
    required this.view,
    required this.size,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        for (final (at, place) in placePlusButtons(rooms, view, size))
          Positioned.fromRect(
            rect: Rect.fromCircle(center: at, radius: _apart / 2),
            child: Tooltip(
              message: _describe(place),
              child: Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onAdd(place),
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: actionBlue,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: mapInk.withValues(alpha: 0.3),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.add_rounded,
                          size: 24, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static String _describe(FreePlace place) {
    final name =
        place.beside.name.isEmpty ? 'the room' : place.beside.name;
    return switch (place.side) {
      WallSide.right => 'Add a room right of $name',
      WallSide.left => 'Add a room left of $name',
      WallSide.above => 'Add a room above $name',
      WallSide.below => 'Add a room below $name',
    };
  }
}

/// Fills an empty floor with the one thing there is to do.
class FirstRoomButton extends StatelessWidget {
  final VoidCallback onAdd;
  const FirstRoomButton({super.key, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 200 * math.min(scale, 1.5),
            maxHeight: 130 * math.min(scale, 1.5),
          ),
          child: CustomPaint(
            foregroundPainter: const _DashedBorder(),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onAdd,
                child: const Center(
                  child: Padding(
                    padding: EdgeInsets.all(10),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_rounded, size: 44, color: actionBlue),
                          SizedBox(height: 4),
                          Text(
                            'Add your first room',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF006BB3),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder();

  @override
  void paint(Canvas canvas, Size size) {
    const dash = 9.0, gap = 6.0;
    final paint = Paint()
      ..color = mapBlue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    final border = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(12)));
    for (final line in border.computeMetrics()) {
      for (var at = 0.0; at < line.length; at += dash + gap) {
        canvas.drawPath(line.extractPath(at, at + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => false;
}
