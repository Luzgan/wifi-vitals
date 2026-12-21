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
import '../data/services/spot_reading.dart';
import '../data/services/survey_guide.dart';
import '../providers/survey_controller.dart';
import 'widgets/floor_list.dart';
import 'widgets/floor_painter.dart';
import 'widgets/map_view.dart';
import 'widgets/name_dialogs.dart';
import 'widgets/signal_image.dart';
import 'widgets/survey_floor_data.dart';
import 'widgets/survey_parts.dart';

/// What a finger does on the plan.
enum _Drag { createRoom, moveRoom, resizeRoom, changeFloor, moveView }

/// A survey of one home: draw its floors and rooms, tap where you stand to
/// measure, and see the signal spread from the measured places.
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
  static const _touch = 24.0;

  /// The plan is never smaller than this, however long the text below it is.
  static const _smallestPlan = 150.0;

  bool _loaded = false;
  bool _drawing = false;

  // ── What is on the canvas ──

  /// Null while the whole plan is shown.
  MapView? _zoomedView;

  /// The part of the plan that "the whole plan" shows. It stays the same until
  /// something does not fit, so that the plan does not jump.
  MapBounds? _wholePlan;
  MapView _view = const MapView(scale: 1, origin: Offset.zero);
  Size _size = Size.zero;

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

  // ── Drawing ──

  int? _roomId;

  /// Where the last finger went down. A drag is only recognized after some
  /// way, but a room has to begin where the finger touched.
  Offset _touchedAt = Offset.zero;
  _Drag? _drag;
  Offset _dragFrom = Offset.zero; // on the plan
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
                      child: panel,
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
      _roomId = null;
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
    final known = _wholePlan;
    if (known == null ||
        content != null &&
            !isInside(content, known, margin: _drawing ? 1 : 0)) {
      _wholePlan = content == null
          ? MapView.emptyPlan
          : _drawing
              ? withSpaceToDraw(content)
              : content;
    }
    return MapView.fit(_wholePlan!, size);
  }

  Widget _buildPlan(SurveyState survey, FloorData data, SurveyGuide guide) {
    final textScale =
        math.min(MediaQuery.textScalerOf(context).scale(13) / 13, 1.4);
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      if (_size != size) {
        // What was in the middle stays there.
        _zoomedView = _zoomedView
            ?.moved(size.center(Offset.zero) - _size.center(Offset.zero));
        _size = size;
      }
      final view = _view = _zoomedView ?? _fittedView(data, size);

      final selected = _drawing
          ? data.rooms.where((r) => r.id == _roomId).firstOrNull
          : null;
      // A room that is being changed is drawn by the overlay only.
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
          onScaleUpdate: _onScaleUpdate,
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
                      textScale: textScale,
                    ),
                  ),
                ),
                CustomPaint(
                  painter: FloorOverlayPainter(
                    view: view,
                    room: _dragRoom ?? selected,
                    handles: _dragRoom == null,
                    measuringAt: measuring == null
                        ? null
                        : Offset(measuring.x, measuring.y),
                    progress: measuring == null
                        ? 0
                        : measuring.elapsed.inMilliseconds /
                            SpotReading.total.inMilliseconds,
                    secondsLeft: (left.inMilliseconds / 1000).ceil(),
                    showExample:
                        _drawing && data.bounds == null && _drag == null,
                    textScale: textScale,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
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
      setState(() => _roomId = _roomAt(data, place)?.id);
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
    if (!_drawing) {
      _drag = _zoomedView == null ? _Drag.changeFloor : _Drag.moveView;
      return;
    }

    final from = _view.toPlan(_touchedAt);
    final room = data.rooms.where((r) => r.id == _roomId).firstOrNull;
    final fixedCorner = room == null ? null : _cornerAcross(room, from);

    setState(() {
      if (room != null && fixedCorner != null) {
        _drag = _Drag.resizeRoom;
        _dragFrom = fixedCorner;
        _dragRoom = _roomBefore = room;
      } else if (room != null && room.contains(from.dx, from.dy)) {
        _drag = _Drag.moveRoom;
        _dragFrom = from;
        _dragRoom = _roomBefore = room;
      } else {
        _drag = _Drag.createRoom;
        _dragFrom = Offset(_snap(from.dx), _snap(from.dy));
      }
    });
  }

  /// When [place] is on a corner of [room], the corner across from it.
  Offset? _cornerAcross(Room room, Offset place) {
    final reach = _touch / _view.scale;
    for (final (x, acrossX) in [
      (room.left, room.right),
      (room.right, room.left),
    ]) {
      for (final (y, acrossY) in [
        (room.bottom, room.top),
        (room.top, room.bottom),
      ]) {
        if ((Offset(x, y) - place).distance < reach) {
          return Offset(acrossX, acrossY);
        }
      }
    }
    return null;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    switch (_drag) {
      case null:
        break;
      case _Drag.moveView:
        final factor = details.scale / _lastZoom;
        _lastZoom = details.scale;
        setState(() => _zoomedView = _view
            .moved(details.focalPointDelta)
            .zoomed(factor, details.localFocalPoint));
      case _Drag.changeFloor:
        final by = details.focalPointDelta.dx;
        // Where there is no floor, the plan hardly moves.
        final stuck = _neighbor(_slide.value + by < 0 ? 1 : -1) == null;
        _slide.value += stuck ? by * 0.2 : by;
      case _Drag.moveRoom:
        final to = _view.toPlan(details.localFocalPoint);
        final before = _roomBefore!;
        setState(() => _dragRoom = before.copyWith(
              left: _snap(before.left + to.dx - _dragFrom.dx),
              bottom: _snap(before.bottom + to.dy - _dragFrom.dy),
            ));
      case _Drag.createRoom || _Drag.resizeRoom:
        _stretchRoom(_view.toPlan(details.localFocalPoint));
    }
  }

  void _stretchRoom(Offset to) {
    final before = _roomBefore;
    final box = Room.between(
      _dragFrom.dx,
      _dragFrom.dy,
      _snap(to.dx),
      _snap(to.dy),
      sessionId: widget.sessionId,
      floor: _state.floor,
    );
    final bigEnough = box.width >= _smallestRoom && box.height >= _smallestRoom;
    if (before == null) {
      setState(() => _dragRoom = bigEnough ? box : null);
    } else if (bigEnough) {
      setState(() => _dragRoom = before.copyWith(
            left: box.left,
            bottom: box.bottom,
            width: box.width,
            height: box.height,
          ));
    }
  }

  void _onScaleEnd(ScaleEndDetails details, FloorData data) {
    final drag = _drag;
    final room = _dragRoom;
    // Another finger came down: the user wants to zoom.
    final goesOn = details.pointerCount > 0;
    setState(() {
      _drag = null;
      _dragRoom = null;
      _roomBefore = null;
    });

    switch (drag) {
      case null:
        break;
      case _Drag.moveView:
        // Zoomed out again: from here on, a finger changes the floor.
        if (!_drawing &&
            _view.scale <= _fittedView(data, _size).scale * 1.05) {
          setState(() => _zoomedView = null);
        }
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
      case _Drag.createRoom:
        if (!goesOn && room != null) _createRoom(room);
      case _Drag.moveRoom || _Drag.resizeRoom:
        if (!goesOn && room != null) _survey.updateRoom(room);
    }
  }

  /// Rooms fall into place on every half meter.
  static double _snap(double meters) => (meters * 2).roundToDouble() / 2;

  // ── Rooms ──

  Future<void> _createRoom(Room room) async {
    final stored = await _survey.addRoom(room);
    if (!mounted) return;
    setState(() => _roomId = stored.id);
    await _nameRoom(stored);
  }

  Future<void> _nameRoom(Room room) async {
    final others =
        _state.roomsOn(room.floor).where((r) => r.id != room.id).toList();
    final name = await askRoomName(context, room: room, others: others);
    if (name == null || !mounted) return;
    await _survey.updateRoom(room.copyWith(name: name));
    // Nothing selected, so that the next drag draws a new room.
    if (mounted) setState(() => _roomId = null);
  }

  void _deleteRoom(Room room) {
    _survey.deleteRoom(room.id!);
    setState(() => _roomId = null);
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
          duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    }
  }

  void _forgetFloor() {
    _roomId = null;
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
      return GuidePanel(
        title: _nameOf(room),
        count: roomSize(room),
        text: 'Drag the room to move it, or a corner to change its size.',
        actions: [
          GuideAction('Name', () => _nameRoom(room)),
          GuideAction('Delete', () => _deleteRoom(room)),
        ],
      );
    }
    if (rooms.isEmpty) {
      return const GuidePanel(
        title: 'Draw your first room',
        text: 'Put your finger on one corner and drag to the opposite one. '
            'It does not have to be exact.',
      );
    }
    return GuidePanel(
      title: 'Draw the next room',
      text: 'Tap a room to change it. All rooms there? Then go on.',
      actions: [
        GuideAction('Start measuring', () => _setDrawing(false), main: true),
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
            ? 'Outside the rooms'
            : 'This floor has no rooms yet';
    final count =
        here == null ? null : 'Room ${guide.number} of ${guide.rooms.length}';
    if (measuring) {
      return GuidePanel(
        title: title,
        count: count,
        text: 'Stay where you are. The phone vibrates when it is done.',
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
          GuideAction('Draw rooms', () => _setDrawing(true), main: true)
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
          ? 'Draw them first, then come back to measure.'
          : 'Tap where you stand to measure, or draw the rooms first.';
    }
    if (guide.readings == 0) {
      return 'Stand anywhere in this room, then tap that place on the plan.';
    }
    return isCovered(here, data.signal)
        ? 'This room is covered. You can still tap more places.'
        : 'Tap more places in this room, best where it is still pale.';
  }

  Widget _buildResultPanel(SurveyState survey) {
    final result = _result(survey);
    final missing = result.missing;
    final weakest = result.weakest;
    final where = result.weakestRoom;
    final place = [
      where == null ? 'outside the rooms' : _nameOf(where),
      if (survey.floors.length > 1) ?result.weakestFloor?.name,
      if (weakest != null)
        weakest.connected ? '${weakest.rssi} dBm' : 'no WiFi',
    ].join(', ');
    return GuidePanel(
      title: 'Your home is measured',
      text: [
        if (weakest != null) 'Weakest place: $place.',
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

  /// Zoom out when [room] is not completely on the screen.
  void _bringIntoView(List<Room> room) {
    final view = _zoomedView;
    if (view == null) return;
    final screen = (Offset.zero & _size).inflate(1);
    final visible = room.every((box) {
      final rect = roomRect(view, box);
      return screen.contains(rect.topLeft) && screen.contains(rect.bottomRight);
    });
    if (!visible) _showWholePlan();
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
