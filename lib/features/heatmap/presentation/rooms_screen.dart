import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/room.dart';
import '../data/models/survey_floor.dart';
import '../data/services/floor_plan.dart';
import '../data/services/free_places.dart';
import '../providers/heatmap_providers.dart';
import '../providers/survey_controller.dart';
import 'plan_screen.dart';
import 'widgets/floor_list.dart';
import 'widgets/floor_painter.dart';
import 'widgets/name_dialogs.dart';
import 'widgets/plus_buttons.dart';
import 'widgets/survey_floor_data.dart';
import 'widgets/survey_parts.dart';
import 'widgets/survey_texts.dart';

/// The rooms and floors of a map: add, name, resize, move and delete them.
///
/// Everything has a button that can be seen. Gestures are only a faster way.
class RoomsScreen extends ConsumerStatefulWidget {
  final String mapId;
  const RoomsScreen({super.key, required this.mapId});

  @override
  ConsumerState<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends PlanScreenState<RoomsScreen> {
  static const _smallestRoom = 1.0; // m

  /// How close to a dot a finger has to be, in pixels.
  static const _touch = 26.0;

  /// The room that is being changed.
  int? _roomId;

  /// Whether that room was just added.
  bool _isNew = false;

  /// Whether the names to choose from are shown for it.
  bool _naming = false;

  /// Whether a new room is being stored.
  bool _adding = false;

  // ── The room under the finger ──
  Offset _dragFrom = Offset.zero; // on the plan
  WallSide? _dragSide; // null when the whole room is moved
  Room? _roomBefore;
  Room? _dragRoom; // how the room looks right now

  @override
  OpenPlan get plan => (mapId: widget.mapId, sessionId: null);

  @override
  bool get changesRooms => true;

  @override
  String titleOf(SurveyState survey) => survey.map!.name;

  /// Also with one floor, because more can be added there.
  @override
  bool showsFloorBar(SurveyState survey) => true;

  @override
  Widget build(BuildContext context) {
    final survey = ref.watch(surveyProvider(plan));
    if (survey.loading) return const LoadingScreen();
    if (survey.map == null) {
      return const MissingScreen('This map does not exist');
    }
    return buildScreen(survey);
  }

  // ── Plan ──

  @override
  Room? openRoom(FloorData data) =>
      data.rooms.where((r) => r.id == _roomId).firstOrNull;

  @override
  Room? get draggedRoom => _dragRoom;

  @override
  List<Widget> buildPlanButtons(FloorData data) => [
        if (data.bounds == null)
          FirstRoomButton(onAdd: _addRoom)
        else if (openRoom(data) == null)
          PlusButtons(
            rooms: data.rooms,
            view: view,
            size: planSize,
            onAdd: _addRoomAt,
          ),
      ];

  @override
  void onTap(Offset at, FloorData data) {
    final open = openRoom(data);
    // A dot is there to be dragged, not to be tapped.
    if (open != null && _sideAt(roomRect(view, open), at) != null) return;
    // A tap next to the room closes it, like "Done".
    setState(() {
      final before = _roomId;
      _closeRoom();
      final room = roomAt(data, view.toPlan(at));
      if (room?.id != before) _roomId = room?.id;
    });
  }

  /// The side whose dot is under the finger.
  WallSide? _sideAt(Rect room, Offset finger) {
    // In a small room, the middle is still there to move it.
    final reach = room.contains(finger)
        ? math.min(_touch, room.shortestSide * 0.3)
        : _touch;
    WallSide? closest;
    var distance = reach;
    for (final (dot, side) in sideDots(room)) {
      final d = (dot - finger).distance;
      if (d < distance) {
        closest = side;
        distance = d;
      }
    }
    return closest;
  }

  @override
  bool startDrag(Offset at, FloorData data) {
    final room = openRoom(data);
    if (room == null) return false;
    final side = _sideAt(roomRect(view, room), at);
    final from = view.toPlan(at);
    if (side == null && !room.contains(from.dx, from.dy)) return false;
    setState(() {
      _dragSide = side;
      _dragFrom = from;
      _dragRoom = _roomBefore = room;
    });
    return true;
  }

  @override
  void updateDrag(Offset at) {
    final by = view.toPlan(at) - _dragFrom;
    final before = _roomBefore!;
    setState(() {
      _dragRoom = _dragSide == null
          ? before.copyWith(
              left: (before.left + by.dx).toHalfMeter(),
              bottom: (before.bottom + by.dy).toHalfMeter(),
            )
          : _stretched(before, by);
    });
  }

  @override
  void endDrag({required bool goesOn}) {
    final room = _dragRoom;
    setState(() {
      _dragSide = null;
      _dragRoom = null;
      _roomBefore = null;
    });
    if (!goesOn && room != null) controller.updateRoom(room);
  }

  /// [room] with the wall under the finger moved by [by] meters.
  Room _stretched(Room room, Offset by) {
    var Room(:left, :right, :bottom, :top) = room;
    switch (_dragSide!) {
      case WallSide.right:
        right = math.max((right + by.dx).toHalfMeter(), left + _smallestRoom);
      case WallSide.left:
        left = math.min((left + by.dx).toHalfMeter(), right - _smallestRoom);
      case WallSide.above:
        top = math.max((top + by.dy).toHalfMeter(), bottom + _smallestRoom);
      case WallSide.below:
        bottom = math.min((bottom + by.dy).toHalfMeter(), top - _smallestRoom);
    }
    return room.copyWith(
        left: left, bottom: bottom, width: right - left, height: top - bottom);
  }

  // ── Rooms ──

  /// Add a room where there is space, for the button in the panel.
  void _addRoom() {
    final rooms = survey.roomsOn(survey.floor);
    if (rooms.isEmpty) {
      // In the middle of what is on the screen.
      final middle = view.toPlan(planSize.center(Offset.zero));
      _storeRoom((middle.dx - 2).toHalfMeter(), (middle.dy - 2).toHalfMeter(),
          4, 4);
      return;
    }
    // Where a + is, or else next to everything.
    final places = placePlusButtons(rooms, view, planSize);
    final place = places.firstOrNull?.$2 ?? freePlaces(rooms).firstOrNull;
    if (place != null) {
      _addRoomAt(place);
    } else {
      _storeRoom(rooms.map((r) => r.right).reduce(math.max),
          rooms.last.bottom, 3, 3);
    }
  }

  void _addRoomAt(FreePlace place) =>
      _storeRoom(place.left, place.bottom, place.width, place.height);

  Future<void> _storeRoom(
      double left, double bottom, double width, double height) async {
    // One at a time, also after a double tap.
    if (_adding || _roomId != null) return;
    _adding = true;
    final floor = survey.floor;
    final stored = await controller.addRoom(Room(
      mapId: widget.mapId,
      floor: floor,
      name: newRoomName(survey.roomsOn(floor)),
      left: left,
      bottom: bottom,
      width: width,
      height: height,
    ));
    _adding = false;
    if (!mounted || survey.floor != floor) return;
    setState(() {
      _roomId = stored.id;
      _isNew = true;
      _naming = true;
      bringIntoView([stored]);
    });
  }

  void _closeRoom() {
    _roomId = null;
    _isNew = false;
    _naming = false;
  }

  void _deleteRoom(Room room) {
    controller.deleteRoom(room.id!);
    setState(_closeRoom);
  }

  // ── Floors ──

  @override
  void onFloorChanged() => _closeRoom();

  @override
  Future<void> openFloorList() async {
    final choice = await showFloorList(
      context,
      floors: survey.floors,
      selected: survey.floor,
      boxes: survey.rooms,
      canChange: true,
    );
    if (!mounted) return;
    switch (choice) {
      case null:
        break;
      case ShowFloor(:final floor):
        showFloor(floor);
      case RenameFloor(:final floor):
        await _renameFloor(floor);
      case DeleteFloor(:final floor):
        await _deleteFloor(floor);
      case AddFloor(:final above):
        await controller.addFloor(above: above);
        if (mounted) forgetFloor();
    }
  }

  Future<void> _renameFloor(SurveyFloor floor) async {
    final name =
        await askName(context, title: 'Name of the floor', current: floor.name);
    if (name != null) await controller.renameFloor(floor.level, name);
  }

  Future<void> _deleteFloor(SurveyFloor floor) async {
    final rooms = joinRooms(survey.roomsOn(floor.level)).length;
    final measured = await ref
        .read(heatmapDatabaseProvider)
        .isMeasured(widget.mapId, floor.level);
    if (!mounted) return;
    final gone = [
      if (rooms == 1) 'its room' else if (rooms > 1) 'its $rooms rooms',
      if (measured) 'everything measured there',
    ].join(' and ');
    final sure = await choose<bool>(
      context,
      title: 'Delete "${floor.name}"?',
      text: gone.isEmpty
          ? 'It has no rooms yet.'
          : '${gone[0].toUpperCase()}${gone.substring(1)} will be gone.',
      options: const [
        Choice('Cancel', false),
        Choice('Delete', true, takesAway: true),
      ],
    );
    if (sure != true) return;
    await controller.deleteFloor(floor.level);
    if (mounted) forgetFloor();
  }

  // ── Panel ──

  @override
  Widget buildPanel(SurveyState survey, FloorData data) {
    final rooms = data.rooms;
    final room = openRoom(data);
    if (room != null) return _buildRoomPanel(room, rooms);

    final add = GuideAction('Add room', _addRoom, main: true);
    final save = GuideAction('Save map', () => Navigator.pop(context));
    if (rooms.isEmpty) {
      return GuidePanel(
        title: 'Add your first room',
        text: 'Start with the room you\'re in. A rough size is enough.',
        actions: [add, if (survey.rooms.isNotEmpty) save],
      );
    }
    return GuidePanel(
      title: 'Add the next room',
      text: 'Tap a + where the next room is. '
          '${rooms.length == 1 ? 'Tap a room to change it.' : 'Got them all? Save the map.'}',
      actions: [add, save],
    );
  }

  Widget _buildRoomPanel(Room room, List<Room> rooms) {
    final done = GuideAction('Done', () => setState(_closeRoom), main: true);
    final size = roomSize(_dragRoom ?? room);
    if (_naming) {
      return GuidePanel(
        title: 'Which room is it?',
        count: size,
        text: 'Pick a name, then drag the blue dots to set the size.',
        choices: RoomNameChips(
          room: room,
          others: rooms.where((r) => r.id != room.id).toList(),
          onPicked: (name) => controller.updateRoom(room.copyWith(name: name)),
        ),
        actions: [
          done,
          GuideAction(_isNew ? 'Remove' : 'Delete', () => _deleteRoom(room)),
        ],
      );
    }
    return GuidePanel(
      title: nameOf(room),
      count: size,
      text: 'Drag a blue dot to resize in half-meter steps. Drag the room to '
          'move it.',
      actions: [
        done,
        GuideAction('Rename', () => setState(() => _naming = true)),
        GuideAction('Delete', () => _deleteRoom(room)),
      ],
    );
  }
}
