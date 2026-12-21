import '../models/heatmap_point.dart';
import '../models/room.dart';
import '../models/survey_floor.dart';
import 'floor_plan.dart';
import 'signal_map.dart';

/// Where the button leads that goes on.
sealed class NextStep {
  const NextStep();
}

class NextRoom extends NextStep {
  final List<Room> room;
  const NextRoom(this.room);
}

class NextFloor extends NextStep {
  final SurveyFloor floor;
  const NextFloor(this.floor);
}

/// Every room has a reading or was skipped.
class ShowResult extends NextStep {
  const ShowResult();
}

/// Leads through a survey, room by room and floor by floor.
///
/// It only says what comes next. The user decides when to go on, and can
/// measure anywhere else at any time.
class SurveyGuide {
  /// The rooms of the floor, in the order they were drawn.
  final List<List<Room>> rooms;

  /// The room to measure in. Null when the user is outside of all rooms.
  final List<Room>? here;

  /// How many places were measured in [here].
  final int readings;

  /// What the button leads to.
  final NextStep next;

  const SurveyGuide._({
    required this.rooms,
    required this.here,
    required this.readings,
    required this.next,
  });

  /// [hereId] is any box of the room the user is in. Without it, that is the
  /// first room to measure.
  factory SurveyGuide.of({
    required List<SurveyFloor> floors,
    required List<Room> boxes,
    required List<HeatmapPoint> points,
    required int floor,
    int? hereId,
    bool outside = false,
    Set<int> skippedRooms = const {},
    Set<int> skippedFloors = const {},
  }) {
    bool isOpen(List<Room> room) =>
        !room.any((box) => skippedRooms.contains(box.id)) &&
        readingsIn(room, points) == 0;

    final rooms = _roomsOn(floor, boxes);
    final open = rooms.where(isOpen).toList();
    final here = outside
        ? null
        : rooms
                .where((room) => room.any((box) => box.id == hereId))
                .firstOrNull ??
            open.firstOrNull ??
            rooms.firstOrNull;

    // The rooms after this one come first, then those that were passed over.
    final number = here == null ? -1 : rooms.indexOf(here);
    final others = open.where((room) => room != here);
    final nextRoom =
        others.where((room) => rooms.indexOf(room) > number).firstOrNull ??
            others.firstOrNull;

    bool isFloorOpen(SurveyFloor other) {
      if (other.level == floor) return false;
      final rooms = _roomsOn(other.level, boxes);
      return rooms.isEmpty
          ? !skippedFloors.contains(other.level)
          : rooms.any(isOpen);
    }

    final openFloors = floors.where(isFloorOpen);
    final nextFloor =
        openFloors.where((other) => other.level > floor).firstOrNull ??
            openFloors.firstOrNull;

    return SurveyGuide._(
      rooms: rooms,
      here: here,
      readings: here == null ? 0 : readingsIn(here, points),
      next: nextRoom != null
          ? NextRoom(nextRoom)
          : nextFloor != null
              ? NextFloor(nextFloor)
              : const ShowResult(),
    );
  }

  /// Which room [here] is, counted from 1.
  int get number => here == null ? 0 : rooms.indexOf(here!) + 1;
}

List<List<Room>> _roomsOn(int floor, List<Room> boxes) =>
    joinRooms(boxes.where((box) => box.floor == floor).toList());

/// How many of [points] are in [room].
int readingsIn(List<Room> room, List<HeatmapPoint> points) => points
    .where((p) => room.any((box) => box.floor == p.floor && box.contains(p.x, p.y)))
    .length;

/// Whether hardly any of [room] is still pale on the map.
bool isCovered(List<Room> room, SignalMap signal) {
  // Up to 2.7 m from a reading.
  const strong = 0.65;
  const enough = 0.85;
  var squares = 0;
  var known = 0;
  for (final box in room) {
    for (var x = box.left + 0.25; x < box.right; x += 0.5) {
      for (var y = box.bottom + 0.25; y < box.top; y += 0.5) {
        squares++;
        if (signal.opacityAt(x, y) >= strong) known++;
      }
    }
  }
  return squares > 0 && known >= squares * enough;
}

/// What a survey found out.
class SurveyResult {
  /// The place with the weakest signal. Null when nothing was measured.
  final HeatmapPoint? weakest;

  /// Where [weakest] is. The room is null outside of all rooms.
  final Room? weakestRoom;
  final SurveyFloor? weakestFloor;

  /// The rooms without a reading, from the lowest floor to the highest.
  final List<List<Room>> missing;

  /// How many rooms the home has.
  final int rooms;

  const SurveyResult._({
    required this.weakest,
    required this.weakestRoom,
    required this.weakestFloor,
    required this.missing,
    required this.rooms,
  });

  factory SurveyResult.of({
    required List<SurveyFloor> floors,
    required List<Room> boxes,
    required List<HeatmapPoint> points,
  }) {
    final weakest = points.isEmpty
        ? null
        : points.reduce((a, b) => b.rssi < a.rssi ? b : a);
    final rooms = [
      for (final floor in floors) ..._roomsOn(floor.level, boxes),
    ];
    return SurveyResult._(
      weakest: weakest,
      weakestRoom: weakest == null
          ? null
          : boxes
              .where((box) => readingsIn([box], [weakest]) > 0)
              .firstOrNull,
      weakestFloor: floors.where((f) => f.level == weakest?.floor).firstOrNull,
      missing: [
        for (final room in rooms)
          if (readingsIn(room, points) == 0) room,
      ],
      rooms: rooms.length,
    );
  }

  /// Whether every room was measured.
  bool get isComplete => rooms > 0 && missing.isEmpty;
}
