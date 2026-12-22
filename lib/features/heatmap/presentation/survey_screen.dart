import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/signal_utils.dart';
import '../data/models/heatmap_point.dart';
import '../data/models/room.dart';
import '../data/models/survey_floor.dart';
import '../data/services/floor_plan.dart';
import '../data/services/free_places.dart';
import '../data/services/spot_reading.dart';
import '../data/services/survey_guide.dart';
import '../providers/survey_controller.dart';
import 'widgets/floor_list.dart';
import 'widgets/floor_painter.dart';
import 'widgets/map_view.dart';
import 'widgets/name_dialogs.dart';
import 'widgets/plus_buttons.dart';
import 'widgets/signal_image.dart';
import 'widgets/survey_floor_data.dart';
import 'widgets/survey_parts.dart';

/// What a finger does on the plan.
enum _Drag { moveRoom, resizeRoom, changeFloor, moveView }

/// A survey of one home: add its floors and rooms, tap where you stand to
/// measure, and see the signal spread from the measured places.
///
/// Everything has a button that can be seen. Gestures are only a faster way.
///
/// The panel at the bottom always says what to do next. It leads from room to
/// room, but only the user decides when to go on.
class SurveyScreen extends ConsumerStatefulWidget {
  final String sessionId;
  const SurveyScreen({super.key, required this.sessionId});

  @override
  ConsumerState<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends ConsumerState<SurveyScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _smallestRoom = 1.0; // m

  /// How close a finger has to be, in pixels.
  static const _touch = 26.0;

  /// The plan is never smaller than this, however long the text below it is.
  static const _smallestPlan = 150.0;

  static const _quick = Duration(milliseconds: 220);

  bool _loaded = false;

  /// Whether the tab with the rooms is open, or the one to measure.
  bool _drawing = false;

  // ── What is on the canvas ──

  /// Null while the whole plan is shown.
  MapView? _zoomedView;

  /// The part of the plan that "the whole plan" shows. It stays the same until
  /// something does not fit, so that the plan does not jump.
  MapBounds? _wholePlan;
  MapView _view = const MapView(scale: 1, origin: Offset.zero);
  Size _size = Size.zero;

  /// The floor that was drawn last.
  int? _shownFloor;

  /// How far the plan is moved to the side while the floor changes, in pixels.
  late final AnimationController _slide;

  // ── Measuring ──

  /// A box of the room the user is in. Null for the first one to measure.
  int? _hereId;

  /// Whether the last tap was outside of all rooms.
  bool _outside = false;

  /// The reading that was just taken or tapped.
  int? _pointId;

  /// Readings taken since the survey was opened, to undo them.
  final _taken = <int>[];

  final _skippedRooms = <int>{};
  final _skippedFloors = <int>{};

  /// Whether the panel shows what the survey found out.
  bool _finished = false;

  // ── Rooms ──

  /// The room that is being changed.
  int? _roomId;

  /// Whether that room was just added.
  bool _isNew = false;

  /// Whether the names to choose from are shown for it.
  bool _naming = false;

  /// Where the last finger went down. A drag is only recognized after some
  /// way, but it belongs to what the finger touched.
  Offset _touchedAt = Offset.zero;
  _Drag? _drag;
  Offset _dragFrom = Offset.zero; // on the plan
  WallSide? _dragSide;
  Room? _dragRoom; // how the room looks right now
  Room? _roomBefore;
  double _lastZoom = 1;

  // ── The floor on the screen ──
  FloorData? _data;
  (List<Room>, List<HeatmapPoint>, int)? _dataFor;
  ui.Image? _colors;
  FloorData? _colorsFor;

  SurveyController get _survey =>
      ref.read(surveyProvider(widget.sessionId).notifier);
  SurveyState get _state => ref.read(surveyProvider(widget.sessionId));

  @override
  void initState() {
    super.initState();
    _slide = AnimationController.unbounded(vsync: this, value: 0);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _slide.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Nobody can tell where the phone is while the app is hidden.
    if (state == AppLifecycleState.hidden) _survey.cancelMeasuring();
  }

  /// What is on the current floor, worked out again only when it changed.
  FloorData _dataOf(SurveyState survey) {
    final key = (survey.rooms, survey.points, survey.floor);
    if (_data == null || key != _dataFor) {
      _dataFor = key;
      _data = FloorData.of(survey, survey.floor);
      unawaited(_renderColors(_data!));
    }
    return _data!;
  }

  Future<void> _renderColors(FloorData data) async {
    final image = await renderSignal(data.signal);
    // The floor may have changed again in the meantime.
    if (!mounted || !identical(data, _data)) return;
    setState(() {
      _colors = image;
      _colorsFor = data;
    });
  }

  SurveyGuide _guide(SurveyState survey) => SurveyGuide.of(
        floors: survey.floors,
        boxes: survey.rooms,
        points: survey.points,
        floor: survey.floor,
        hereId: _hereId,
        outside: _outside,
        skippedRooms: _skippedRooms,
        skippedFloors: _skippedFloors,
      );

  SurveyResult _result(SurveyState survey) => SurveyResult.of(
        floors: survey.floors,
        boxes: survey.rooms,
        points: survey.points,
      );

  @override
  Widget build(BuildContext context) {
    final survey = ref.watch(surveyProvider(widget.sessionId));
    if (survey.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (survey.session == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This survey does not exist')),
      );
    }
    if (!_loaded) {
      _loaded = true;
      _drawing = survey.rooms.isEmpty && survey.points.isEmpty;
      _finished = _result(survey).isComplete;
    }

    final data = _dataOf(survey);
    final guide = _guide(survey);
    final floor = _floorOf(survey);
    final plan = ColoredBox(
      color: const Color(0xFFF0F1F5),
      child: ClipRect(child: _buildPlan(survey, data, guide)),
    );
    final panel = _drawing
        ? _buildDrawPanel(survey)
        : _buildMeasurePanel(survey, data, guide);

    return Scaffold(
      backgroundColor: Colors.white,
      // The keyboard covers the plan instead of squeezing it.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(survey),
            SurveyTabs(drawing: _drawing, onChanged: _setDrawing),
            FloorBar(
              name: floor.name,
              number: survey.floors.indexOf(floor) + 1,
              count: survey.floors.length,
              onStep: _stepFloor,
              onOpenList: _openFloorList,
            ),
            Expanded(
              child: LayoutBuilder(builder: (context, space) {
                // A phone on its side has space for the text next to the plan.
                if (space.maxWidth > 560 &&
                    space.maxWidth > space.maxHeight * 1.3) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: plan),
                      SizedBox(
                        width: math.min(space.maxWidth * 0.42, 420),
                        child: panel,
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: plan),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: math.max(space.maxHeight - _smallestPlan,
                            space.maxHeight / 2),
                      ),
                      child: MediaQuery.disableAnimationsOf(context)
                          ? panel
                          : AnimatedSize(
                              duration: _quick,
                              curve: Curves.easeOut,
                              alignment: Alignment.topCenter,
                              child: panel,
                            ),
                    ),
                  ],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(SurveyState survey) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.pop(context),
          tooltip: 'Back',
          constraints: const BoxConstraints.tightFor(width: 52, height: 52),
          icon: const Icon(Icons.arrow_back_rounded, color: mapInk),
        ),
        Expanded(
          child: Text(
            survey.session!.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: mapInk,
            ),
          ),
        ),
        const SizedBox(width: 16),
      ],
    );
  }

  /// Go to the other tab, and forget what was selected on this one.
  void _setDrawing(bool drawing) {
    _survey.cancelMeasuring();
    setState(() {
      _drawing = drawing;
      _closeRoom();
      _pointId = null;
      _hereId = null;
      _outside = false;
      _finished = !drawing && _result(_state).isComplete;
      _showWholePlan();
    });
  }

  // ── Plan ──

  void _showWholePlan() {
    _zoomedView = null;
    _wholePlan = null;
  }

  /// The view that shows the whole plan.
  MapView _fittedView(FloorData data, Size size) {
    final content = data.bounds;
    if (content == null) return MapView.fit(MapView.emptyPlan, size);
    final known = _wholePlan;
    if (known == null || !isInside(content, known)) _wholePlan = content;
    if (!_drawing) return MapView.fit(_wholePlan!, size);
    // Space for the + around the rooms.
    return MapView.fit(
      _wholePlan!,
      size,
      margin: math.min(plusMargin, size.shortestSide * 0.28),
      minWidth: 9.5,
    );
  }

  Widget _buildPlan(SurveyState survey, FloorData data, SurveyGuide guide) {
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      final selected = _drawing
          ? data.rooms.where((r) => r.id == _roomId).firstOrNull
          : null;
      if (_size != size) {
        // What was in the middle stays there, unless the names to choose from
        // would cover the room they are for.
        _zoomedView = _zoomedView
            ?.moved(size.center(Offset.zero) - _size.center(Offset.zero));
        _size = size;
        if (selected != null) _bringIntoView([selected]);
      }
      var target = _zoomedView ?? _fittedView(data, size);
      if (_zoomedView == null && selected != null) {
        // The dots on the sides need some space between them.
        target = target.closerTo(
          boundsOf(rooms: [selected])!,
          size,
          shortest: 84,
          margin: math.min(plusMargin, size.shortestSide * 0.2),
        );
      }
      // Only a plan that grows moves smoothly. Fingers and floors do not wait.
      final smooth = _drawing &&
          _zoomedView == null &&
          _shownFloor == survey.floor &&
          !MediaQuery.disableAnimationsOf(context);
      _shownFloor = survey.floor;

      return TweenAnimationBuilder<MapView>(
        tween: MapViewTween(end: target),
        duration: smooth ? _quick : Duration.zero,
        curve: Curves.easeOut,
        builder: (context, view, _) {
          _view = view;
          return _buildCanvas(
            survey: survey,
            data: data,
            guide: guide,
            size: size,
            view: view,
            changing: _dragRoom ?? selected,
          );
        },
      );
    });
  }

  Widget _buildCanvas({
    required SurveyState survey,
    required FloorData data,
    required SurveyGuide guide,
    required Size size,
    required MapView view,
    required Room? changing,
  }) {
    final textScale =
        math.min(MediaQuery.textScalerOf(context).scale(13) / 13, 1.4);
    // A room under the finger is drawn by the overlay only.
    final before = _roomBefore;
    final rooms = before == null
        ? data.rooms
        : data.rooms.where((r) => r.id != before.id).toList();
    final measuring = survey.measuring;
    final left = measuring == null
        ? Duration.zero
        : SpotReading.total - measuring.elapsed;

    return Listener(
      onPointerDown: (event) => _touchedAt = event.localPosition,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => _onTap(details.localPosition, data),
        onScaleStart: (details) => _onScaleStart(details, data),
        onScaleUpdate: (details) => _onScaleUpdate(details, data),
        onScaleEnd: (details) => _onScaleEnd(details, data),
        child: AnimatedBuilder(
          animation: _slide,
          builder: (context, child) => Opacity(
            opacity: (1 - _slide.value.abs() / size.width).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(_slide.value, 0),
              child: child,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: FloorPainter(
                    view: view,
                    rooms: rooms,
                    walls: before == null ? data.walls : wallsOf(rooms),
                    labels: data.labels,
                    points: data.points,
                    signal: (_colorsFor ?? data).signal,
                    colors: _colors,
                    colorsOnlyInRooms: data.measuredOnlyInRooms,
                    showGrid: _drawing,
                    selectedPoint: _pointId,
                    marked: _drawing || _finished
                        ? const []
                        : guide.here ?? const [],
                    fillMarked: guide.readings == 0,
                    changing: changing?.id,
                    textScale: textScale,
                  ),
                ),
              ),
              CustomPaint(
                painter: FloorOverlayPainter(
                  view: view,
                  room: changing,
                  measuringAt: measuring == null
                      ? null
                      : Offset(measuring.x, measuring.y),
                  progress: measuring == null
                      ? 0
                      : measuring.elapsed.inMilliseconds /
                          SpotReading.total.inMilliseconds,
                  secondsLeft: (left.inMilliseconds / 1000).ceil(),
                  textScale: textScale,
                ),
              ),
              if (_drawing && data.bounds == null)
                FirstRoomButton(onAdd: _addRoom)
              else if (_drawing && changing == null)
                PlusButtons(
                  rooms: data.rooms,
                  view: view,
                  size: size,
                  onAdd: _addRoomAt,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The smallest room at [place], so that one drawn inside another can be
  /// reached.
  Room? _roomAt(FloorData data, Offset place) {
    final under = data.rooms
        .where((r) => r.contains(place.dx, place.dy))
        .toList()
      ..sort((a, b) => a.area.compareTo(b.area));
    return under.firstOrNull;
  }

  void _onTap(Offset at, FloorData data) {
    final place = _view.toPlan(at);
    if (_drawing) {
      final open = data.rooms.where((r) => r.id == _roomId).firstOrNull;
      // A dot is there to be dragged, not to be tapped.
      if (open != null && _sideAt(roomRect(_view, open), at) != null) return;
      // A tap next to the room closes it, like "Done".
      setState(() {
        final before = _roomId;
        _closeRoom();
        final room = _roomAt(data, place);
        if (room?.id != before) _roomId = room?.id;
      });
      return;
    }
    // Without anything on the plan, nobody can say where they are.
    if (data.bounds == null) return;

    HeatmapPoint? closest;
    // On a plan that is far away, a place next to a reading is still another
    // place.
    var distance = (_view.scale * 0.6).clamp(10.0, _touch);
    for (final point in data.points) {
      final d = (_view.toCanvas(point.x, point.y) - at).distance;
      if (d < distance) {
        closest = point;
        distance = d;
      }
    }
    if (closest == null) {
      _measure(place, data);
      return;
    }
    _survey.cancelMeasuring();
    setState(() {
      _pointId = closest!.id;
      _goTo(_roomAt(data, Offset(closest.x, closest.y)));
    });
  }

  /// The user is in [room], or outside of all rooms.
  void _goTo(Room? room) {
    _hereId = room?.id;
    _outside = room == null && _state.roomsOn(_state.floor).isNotEmpty;
    _finished = false;
  }

  Future<void> _measure(Offset place, FloorData data) async {
    setState(() {
      _pointId = null;
      _goTo(_roomAt(data, place));
    });
    unawaited(HapticFeedback.selectionClick());
    final point = await _survey.measure(place.dx, place.dy);
    if (point == null || !mounted) return;
    // Can be felt without looking at the screen.
    unawaited(HapticFeedback.heavyImpact());
    setState(() {
      _pointId = point.id;
      _taken.add(point.id!);
    });
  }

  void _onScaleStart(ScaleStartDetails details, FloorData data) {
    _lastZoom = 1;
    if (details.pointerCount > 1) {
      _drag = _Drag.moveView;
      return;
    }
    final room = _drawing
        ? data.rooms.where((r) => r.id == _roomId).firstOrNull
        : null;
    if (room != null) {
      final side = _sideAt(roomRect(_view, room), _touchedAt);
      final from = _view.toPlan(_touchedAt);
      if (side != null || room.contains(from.dx, from.dy)) {
        setState(() {
          _drag = side == null ? _Drag.moveRoom : _Drag.resizeRoom;
          _dragSide = side;
          _dragFrom = from;
          _dragRoom = _roomBefore = room;
        });
        return;
      }
    }
    if (_zoomedView == null) {
      // Next to a dot, a finger is not meant to change the floor.
      _drag = room == null ? _Drag.changeFloor : null;
    } else {
      final swipes =
          !_drawing && _state.floors.length > 1 && _isVisible(data.rooms);
      _drag = swipes ? _Drag.changeFloor : _Drag.moveView;
    }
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

  void _onScaleUpdate(ScaleUpdateDetails details, FloorData data) {
    switch (_drag) {
      case null:
        break;
      case _Drag.moveView:
        final factor = details.scale / _lastZoom;
        _lastZoom = details.scale;
        // Far enough out to have space around the rooms.
        final smallest = _fittedView(data, _size).scale * 0.35;
        final next = _view
            .moved(details.focalPointDelta)
            .zoomed(factor, details.localFocalPoint, smallest: smallest);
        final content = data.bounds;
        setState(() => _zoomedView =
            _view = content == null ? next : next.keeping(content, _size));
      case _Drag.changeFloor:
        final by = details.focalPointDelta.dx;
        // Where there is no floor, the plan hardly moves.
        final stuck = _neighbor(_slide.value + by < 0 ? 1 : -1) == null;
        _slide.value += stuck ? by * 0.2 : by;
      case _Drag.moveRoom:
        final by = _view.toPlan(details.localFocalPoint) - _dragFrom;
        final before = _roomBefore!;
        setState(() => _dragRoom = before.copyWith(
              left: (before.left + by.dx).toHalfMeter(),
              bottom: (before.bottom + by.dy).toHalfMeter(),
            ));
      case _Drag.resizeRoom:
        final by = _view.toPlan(details.localFocalPoint) - _dragFrom;
        setState(() => _dragRoom = _stretched(_roomBefore!, by));
    }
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

  void _onScaleEnd(ScaleEndDetails details, FloorData data) {
    final drag = _drag;
    final room = _dragRoom;
    // Another finger came down: the user wants to zoom.
    final goesOn = details.pointerCount > 0;
    setState(() {
      _drag = null;
      _dragSide = null;
      _dragRoom = null;
      _roomBefore = null;
    });

    switch (drag) {
      case null:
        break;
      case _Drag.moveView:
        // Nearly the size at which everything fits: take exactly that.
        final size = _view.scale / _fittedView(data, _size).scale;
        if (size > 0.95 && size < 1.05) setState(() => _zoomedView = null);
      case _Drag.changeFloor:
        final speed = details.velocity.pixelsPerSecond.dx;
        final step = _slide.value < 0 ? 1 : -1;
        final far = _slide.value.abs() > 70 ||
            speed.abs() > 400 && speed.sign == _slide.value.sign;
        if (!goesOn && far && _neighbor(step) != null) {
          _stepFloor(step);
        } else {
          _slideBack();
        }
      case _Drag.moveRoom || _Drag.resizeRoom:
        if (!goesOn && room != null) _survey.updateRoom(room);
    }
  }

  // ── Rooms ──

  /// Add a room where there is space, for the button in the panel.
  void _addRoom() {
    final rooms = _state.roomsOn(_state.floor);
    if (rooms.isEmpty) {
      // In the middle of what is on the screen.
      final middle = _view.toPlan(_size.center(Offset.zero));
      _storeRoom((middle.dx - 2).toHalfMeter(), (middle.dy - 2).toHalfMeter(),
          4, 4);
      return;
    }
    // Where a + is, or else next to everything.
    final places = placePlusButtons(rooms, _view, _size);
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

  /// Whether a new room is being stored.
  bool _adding = false;

  Future<void> _storeRoom(
      double left, double bottom, double width, double height) async {
    // One at a time, also after a double tap.
    if (_adding || _roomId != null) return;
    _adding = true;
    final floor = _state.floor;
    final stored = await _survey.addRoom(Room(
      sessionId: widget.sessionId,
      floor: floor,
      name: newRoomName(_state.roomsOn(floor)),
      left: left,
      bottom: bottom,
      width: width,
      height: height,
    ));
    _adding = false;
    if (!mounted || _state.floor != floor) return;
    setState(() {
      _roomId = stored.id;
      _isNew = true;
      _naming = true;
      _bringIntoView([stored]);
    });
  }

  void _closeRoom() {
    _roomId = null;
    _isNew = false;
    _naming = false;
  }

  void _deleteRoom(Room room) {
    _survey.deleteRoom(room.id!);
    setState(_closeRoom);
  }

  // ── Floors ──

  SurveyFloor _floorOf(SurveyState survey) =>
      survey.floors.firstWhere((f) => f.level == survey.floor);

  /// The floor above (1) or below (-1). Null when there is none.
  SurveyFloor? _neighbor(int step) {
    final survey = _state;
    final index = survey.floors.indexOf(_floorOf(survey)) + step;
    return index < 0 || index >= survey.floors.length
        ? null
        : survey.floors[index];
  }

  void _stepFloor(int step) {
    final floor = _neighbor(step);
    if (floor != null) _showFloor(floor);
  }

  void _showFloor(SurveyFloor floor) {
    final before = _state.floor;
    if (floor.level == before) return;
    _survey.showFloor(floor.level);
    setState(_forgetFloor);
    // The next one comes in from the side of its arrow.
    _slide.value = _size.width * (floor.level > before ? 0.5 : -0.5);
    _slideBack();
  }

  /// Bring the plan back to its place.
  void _slideBack() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = 0;
    } else {
      _slide.animateTo(0,
          duration: _quick, curve: Curves.easeOut);
    }
  }

  void _forgetFloor() {
    _closeRoom();
    _pointId = null;
    _hereId = null;
    _outside = false;
    _colors = null;
    _colorsFor = null;
    _showWholePlan();
  }

  Future<void> _openFloorList() async {
    _survey.cancelMeasuring();
    final survey = _state;
    final choice = await showFloorList(
      context,
      floors: survey.floors,
      selected: survey.floor,
      boxes: survey.rooms,
      points: survey.points,
    );
    if (!mounted) return;
    switch (choice) {
      case null:
        break;
      case ShowFloor(:final floor):
        _showFloor(floor);
      case RenameFloor(:final floor):
        await _renameFloor(floor);
      case DeleteFloor(:final floor):
        await _deleteFloor(floor);
      case AddFloor(:final above):
        await _survey.addFloor(above: above);
        if (!mounted) return;
        setState(() {
          _forgetFloor();
          _drawing = true;
          _finished = false;
        });
    }
  }

  Future<void> _renameFloor(SurveyFloor floor) async {
    final name =
        await askName(context, title: 'Name of the floor', current: floor.name);
    if (name != null) await _survey.renameFloor(floor.level, name);
  }

  Future<void> _deleteFloor(SurveyFloor floor) async {
    final rooms = joinRooms(_state.roomsOn(floor.level)).length;
    final points = _state.pointsOn(floor.level).length;
    final sure = await choose<bool>(
      context,
      title: 'Delete "${floor.name}"?',
      text: 'This also deletes $rooms ${rooms == 1 ? 'room' : 'rooms'} and '
          '$points ${points == 1 ? 'measurement' : 'measurements'}.',
      options: [('Cancel', false, false), ('Delete', true, true)],
    );
    if (sure != true) return;
    await _survey.deleteFloor(floor.level);
    if (mounted) setState(_forgetFloor);
  }

  // ── Panel ──

  Widget _buildDrawPanel(SurveyState survey) {
    final rooms = survey.roomsOn(survey.floor);
    final room = rooms.where((r) => r.id == _roomId).firstOrNull;
    if (room != null) {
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
            onPicked: (name) => _survey.updateRoom(room.copyWith(name: name)),
          ),
          actions: [
            done,
            GuideAction(_isNew ? 'Remove' : 'Delete', () => _deleteRoom(room)),
          ],
        );
      }
      return GuidePanel(
        title: _nameOf(room),
        count: size,
        text: 'Drag a blue dot to change the size. Drag the room to move it.',
        actions: [
          done,
          GuideAction('Rename', () => setState(() => _naming = true)),
          GuideAction('Delete', () => _deleteRoom(room)),
        ],
      );
    }
    final add = GuideAction('Add room', _addRoom, main: true);
    if (rooms.isEmpty) {
      return GuidePanel(
        title: 'Add your first room',
        text: 'Start with the room you\'re in. A rough size is enough.',
        actions: [add],
      );
    }
    return GuidePanel(
      title: 'Add the next room',
      text: 'Tap a + where the next room is. '
          '${rooms.length == 1 ? 'Tap a room to change it.' : 'Got them all? Start measuring.'}',
      actions: [
        add,
        GuideAction('Start measuring', () => _setDrawing(false)),
      ],
    );
  }

  Widget _buildMeasurePanel(
    SurveyState survey,
    FloorData data,
    SurveyGuide guide,
  ) {
    final measuring = survey.measuring != null;
    if (_finished && !measuring) return _buildResultPanel(survey);

    final here = guide.here;
    final title = here != null
        ? _nameOf(here.first)
        : _outside
            ? 'Outside your rooms'
            : 'This floor has no rooms yet';
    final count =
        here == null ? null : 'Room ${guide.number} of ${guide.rooms.length}';
    if (measuring) {
      return GuidePanel(
        title: title,
        count: count,
        text: 'Stay there. Your phone vibrates when it\'s done.',
        actions: [GuideAction('Cancel', _survey.cancelMeasuring)],
      );
    }

    final point = data.points.where((p) => p.id == _pointId).firstOrNull;
    return GuidePanel(
      title: title,
      count: count,
      text: [
        if (point != null) '${_valueOf(point)}.',
        _hint(data, guide),
      ].join(' '),
      actions: [
        if (guide.rooms.isEmpty)
          GuideAction('Add rooms', () => _setDrawing(true), main: true)
        else
          _goOn(guide),
        if (point != null)
          _taken.lastOrNull == point.id
              ? GuideAction('Undo', _undo)
              : GuideAction('Delete', () => _deletePoint(point)),
      ],
    );
  }

  String _hint(FloorData data, SurveyGuide guide) {
    final here = guide.here;
    if (here == null) {
      if (_outside) return 'Tap in a room to measure there.';
      return data.bounds == null
          ? 'Add them first, then come back to measure.'
          : 'Tap where you stand to measure, or add the rooms first.';
    }
    if (guide.readings == 0) {
      return 'Stand anywhere in this room and tap that spot on the plan.';
    }
    return isCovered(here, data.signal)
        ? 'You\'ve covered this room. You can still measure more spots.'
        : 'Measure another spot where the color is still pale, or go on.';
  }

  Widget _buildResultPanel(SurveyState survey) {
    final result = _result(survey);
    final missing = result.missing;
    final weakest = result.weakest;
    final where = result.weakestRoom;
    final place = [
      where == null ? 'outside your rooms' : _nameOf(where),
      if (survey.floors.length > 1) ?result.weakestFloor?.name,
      if (weakest != null)
        weakest.connected ? '${weakest.rssi} dBm' : 'no WiFi',
    ].join(', ');
    return GuidePanel(
      title: missing.isEmpty
          ? 'Every room is measured'
          : '${result.rooms - missing.length} of ${result.rooms} rooms measured',
      text: [
        if (weakest != null) 'Weakest spot: $place.',
        if (missing.length == 1)
          'Not measured: ${_nameOf(missing.first.first)}.'
        else if (missing.isNotEmpty)
          'Not measured: ${_nameOf(missing.first.first)} and '
              '${missing.length - 1} more.',
      ].join(' '),
      actions: [GuideAction('Measure more', _measureMore)],
    );
  }

  /// The button that is always there. It is blue as soon as the room has a
  /// reading. Before that, it skips the room.
  GuideAction _goOn(SurveyGuide guide) {
    final here = guide.here;
    final ready = here == null || guide.readings > 0;
    void leave() {
      _pointId = null;
      if (!ready) _skippedRooms.addAll(here.map((box) => box.id!));
    }

    switch (guide.next) {
      case NextRoom(:final room):
        final name = room.first.name;
        return GuideAction(
          name.isEmpty ? 'Next room' : 'Next room: $name',
          () => setState(() {
            leave();
            _goTo(room.first);
            _bringIntoView(room);
          }),
          shortLabel: 'Next room',
          main: ready,
        );
      case NextFloor(:final floor):
        return GuideAction(
          'Next floor: ${floor.name}',
          () {
            leave();
            // One without rooms is offered only once.
            _skippedFloors.add(floor.level);
            _showFloor(floor);
          },
          shortLabel: 'Next floor',
          main: ready,
        );
      case ShowResult():
        return GuideAction(
          'Show the result',
          () => setState(() {
            leave();
            _finished = true;
            _showWholePlan();
          }),
          main: ready,
        );
    }
  }

  /// Show the whole plan when [room] is not completely on the screen.
  void _bringIntoView(List<Room> room) {
    if (!_isVisible(room)) _showWholePlan();
  }

  bool _isVisible(List<Room> room) {
    final view = _zoomedView;
    if (view == null) return true;
    final screen = (Offset.zero & _size).inflate(1);
    return room.every((box) {
      final rect = roomRect(view, box);
      return screen.contains(rect.topLeft) && screen.contains(rect.bottomRight);
    });
  }

  /// Go on after the result, with the rooms that were skipped.
  void _measureMore() {
    setState(() {
      _finished = false;
      _skippedRooms.clear();
      _skippedFloors.clear();
      _hereId = null;
      _outside = false;
      _pointId = null;
    });
    final guide = _guide(_state);
    if (guide.next case NextFloor(:final floor) when guide.readings > 0) {
      _showFloor(floor);
    }
  }

  void _undo() {
    _survey.deletePoint(_taken.removeLast());
    // The one before can be undone too, as long as it is in the same room.
    final before = _state
        .pointsOn(_state.floor)
        .where((p) => p.id == _taken.lastOrNull)
        .firstOrNull;
    final here = _guide(_state).here;
    final same =
        before != null && here != null && readingsIn(here, [before]) > 0;
    setState(() => _pointId = same ? before.id : null);
  }

  void _deletePoint(HeatmapPoint point) {
    _taken.remove(point.id);
    _survey.deletePoint(point.id!);
    setState(() => _pointId = null);
  }

  static String _nameOf(Room room) =>
      room.name.isEmpty ? 'Room without a name' : room.name;

  /// A reading in words, like "-60 dBm, good".
  static String _valueOf(HeatmapPoint point) => point.connected
      ? '${point.rssi} dBm, '
          '${qualityLabel(rssiToQuality(point.rssi)).toLowerCase()}'
      : 'No WiFi here';
}
