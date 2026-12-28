import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/heatmap_point.dart';
import '../data/models/room.dart';
import '../data/models/router_spot.dart';
import '../data/models/survey_floor.dart';
import '../data/services/floor_plan.dart';
import '../data/services/spot_reading.dart';
import '../providers/survey_controller.dart';
import 'widgets/floor_painter.dart';
import 'widgets/map_view.dart';
import 'widgets/plus_buttons.dart';
import 'widgets/signal_image.dart';
import 'widgets/survey_floor_data.dart';
import 'widgets/survey_parts.dart';

/// What a finger does on the plan.
enum _Drag { item, changeFloor, moveView }

/// What a screen marks on the plan.
class PlanMarks {
  /// The reading that was just taken or tapped.
  final int? pointId;

  /// The room to measure in.
  final List<Room> room;

  /// Whether [room] is blue inside too.
  final bool fillRoom;

  /// The router that is chosen.
  final int? routerId;

  /// How a router looks while it is under the finger.
  final RouterSpot? draggedRouter;

  /// Whether routers are placed right now. They then cover the readings.
  final bool routersOnTop;

  const PlanMarks({
    this.pointId,
    this.room = const [],
    this.fillRoom = false,
    this.routerId,
    this.draggedRouter,
    this.routersOnTop = false,
  });
}

/// A screen with the plan of a home: one floor at a time, and a panel below it
/// that says what to do next.
///
/// Two fingers zoom. The floor changes with the arrows, or with a swipe.
abstract class PlanScreenState<T extends ConsumerStatefulWidget>
    extends ConsumerState<T> with SingleTickerProviderStateMixin {
  /// The plan is never smaller than this, however long the text below it is.
  static const _smallestPlan = 150.0;

  static const _quick = Duration(milliseconds: 220);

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

  /// Where the last finger went down. A drag is only recognized after some
  /// way, but it belongs to what the finger touched.
  Offset _touchedAt = Offset.zero;
  _Drag? _drag;
  double _lastZoom = 1;

  // ── The floor on the screen ──
  FloorData? _data;
  (List<Room>, List<HeatmapPoint>, int)? _dataFor;
  List<RouterSpot>? _routersFor;
  ui.Image? _colors;
  FloorData? _colorsFor;

  // ── What each screen decides ──

  OpenPlan get plan;

  /// Whether rooms are changed. The plan then has a grid, and space around it.
  bool get changesRooms;

  String titleOf(SurveyState survey);

  /// The button at the top.
  HeaderAction? headerAction(SurveyState survey) => null;

  bool showsFloorBar(SurveyState survey) => survey.floors.length > 1;

  Widget buildPanel(SurveyState survey, FloorData data);

  /// The buttons on the plan.
  List<Widget> buildPlanButtons(FloorData data) => const [];

  PlanMarks marksOf(SurveyState survey, FloorData data) => const PlanMarks();

  /// The room that is open to be changed.
  Room? openRoom(FloorData data) => null;

  /// How that room looks while it is under the finger.
  Room? get draggedRoom => null;

  void onTap(Offset at, FloorData data);

  Future<void> openFloorList();

  /// Another floor is on the screen, or the same one looks different.
  void onFloorChanged() {}

  /// A finger went down at [at]. Whether it drags something from there.
  bool startDrag(Offset at, FloorData data) => false;
  void updateDrag(Offset at) {}

  /// [goesOn] when another finger came down to zoom.
  void endDrag({required bool goesOn}) {}

  // ── For the screens ──

  SurveyController get controller => ref.read(surveyProvider(plan).notifier);
  SurveyState get survey => ref.read(surveyProvider(plan));
  MapView get view => _view;
  Size get planSize => _size;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController.unbounded(vsync: this, value: 0);
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  /// What is on the current floor, worked out again only when it changed.
  FloorData _dataOf(SurveyState survey) {
    final key = (survey.rooms, survey.points, survey.floor);
    // Routers do not change the colors, which are the slow part.
    final signal = key == _dataFor ? _data?.signal : null;
    if (signal == null || !identical(survey.routers, _routersFor)) {
      _dataFor = key;
      _routersFor = survey.routers;
      final data =
          _data = FloorData.of(survey, survey.floor, signal: signal);
      if (signal == null) unawaited(_renderColors(data));
    }
    return _data!;
  }

  Future<void> _renderColors(FloorData data) async {
    final image = await renderSignal(data.signal);
    // The floor may have changed again in the meantime.
    if (!mounted || !identical(data.signal, _data?.signal)) return;
    setState(() {
      _colors = image;
      _colorsFor = data;
    });
  }

  /// The whole screen for a [survey] that is loaded.
  Widget buildScreen(SurveyState survey) {
    final data = _dataOf(survey);
    final floor = floorOf(survey);
    final plan = ColoredBox(
      color: const Color(0xFFF0F1F5),
      child: ClipRect(child: _buildPlan(survey, data)),
    );
    final panel = buildPanel(survey, data);

    return Scaffold(
      backgroundColor: Colors.white,
      // The keyboard covers the plan instead of squeezing it.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(titleOf(survey), action: headerAction(survey)),
            if (showsFloorBar(survey))
              FloorBar(
                name: floor.name,
                number: survey.floors.indexOf(floor) + 1,
                count: survey.floors.length,
                onStep: stepFloor,
                onOpenList: openFloorList,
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

  // ── Plan ──

  void showWholePlan() {
    _zoomedView = null;
    _wholePlan = null;
  }

  /// Show the whole plan when [room] is not completely on the screen.
  void bringIntoView(List<Room> room) {
    if (!_isVisible(room)) showWholePlan();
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

  /// The smallest room at [place], so that one drawn inside another can be
  /// reached.
  Room? roomAt(FloorData data, Offset place) {
    final under = data.rooms
        .where((r) => r.contains(place.dx, place.dy))
        .toList()
      ..sort((a, b) => a.area.compareTo(b.area));
    return under.firstOrNull;
  }

  /// The view that shows the whole plan.
  MapView _fittedView(FloorData data, Size size) {
    final content = data.bounds;
    if (content == null) return MapView.fit(MapView.emptyPlan, size);
    final known = _wholePlan;
    if (known == null || !isInside(content, known)) _wholePlan = content;
    if (!changesRooms) return MapView.fit(_wholePlan!, size);
    // Space for the + around the rooms.
    return MapView.fit(
      _wholePlan!,
      size,
      margin: math.min(plusMargin, size.shortestSide * 0.28),
      minWidth: 9.5,
    );
  }

  Widget _buildPlan(SurveyState survey, FloorData data) {
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      final open = openRoom(data);
      if (_size != size) {
        // What was in the middle stays there, unless the names to choose from
        // would cover the room they are for.
        _zoomedView = _zoomedView
            ?.moved(size.center(Offset.zero) - _size.center(Offset.zero));
        _size = size;
        if (open != null) bringIntoView([open]);
      }
      var target = _zoomedView ?? _fittedView(data, size);
      if (_zoomedView == null && open != null) {
        // The dots on the sides need some space between them.
        target = target.closerTo(
          boundsOf(rooms: [open])!,
          size,
          shortest: 84,
          margin: math.min(plusMargin, size.shortestSide * 0.2),
        );
      }
      // Only a plan that grows moves smoothly. Fingers and floors do not wait.
      final smooth = changesRooms &&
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
          return _buildCanvas(survey, data, draggedRoom ?? open);
        },
      );
    });
  }

  Widget _buildCanvas(SurveyState survey, FloorData data, Room? changing) {
    final textScale =
        math.min(MediaQuery.textScalerOf(context).scale(13) / 13, 1.4);
    // A room under the finger is drawn by the overlay only.
    final dragged = draggedRoom;
    final rooms = dragged == null
        ? data.rooms
        : data.rooms.where((r) => r.id != dragged.id).toList();
    final marks = marksOf(survey, data);
    final router = marks.draggedRouter;
    final measuring = survey.measuring;
    final left = measuring == null
        ? Duration.zero
        : SpotReading.total - measuring.elapsed;

    return Listener(
      onPointerDown: (event) => _touchedAt = event.localPosition,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => onTap(details.localPosition, data),
        onScaleStart: (details) => _onScaleStart(details, data),
        onScaleUpdate: (details) => _onScaleUpdate(details, data),
        onScaleEnd: (details) => _onScaleEnd(details, data),
        child: AnimatedBuilder(
          animation: _slide,
          builder: (context, child) => Opacity(
            opacity: (1 - _slide.value.abs() / _size.width).clamp(0.0, 1.0),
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
                    view: _view,
                    rooms: rooms,
                    walls: dragged == null ? data.walls : wallsOf(rooms),
                    labels: data.labels,
                    points: data.points,
                    routers: router == null
                        ? data.routers
                        : data.routers
                            .where((r) => r.id != router.id)
                            .toList(),
                    signal: (_colorsFor ?? data).signal,
                    colors: _colors,
                    colorsOnlyInRooms: data.measuredOnlyInRooms,
                    showMeters: changesRooms,
                    selectedPoint: marks.pointId,
                    selectedRouter: marks.routerId,
                    routersOnTop: marks.routersOnTop,
                    marked: marks.room,
                    fillMarked: marks.fillRoom,
                    changing: changing?.id,
                    textScale: textScale,
                  ),
                ),
              ),
              CustomPaint(
                painter: FloorOverlayPainter(
                  view: _view,
                  room: changing,
                  router: router,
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
              ...buildPlanButtons(data),
            ],
          ),
        ),
      ),
    );
  }

  // ── Fingers ──

  void _onScaleStart(ScaleStartDetails details, FloorData data) {
    _lastZoom = 1;
    if (details.pointerCount > 1) {
      _drag = _Drag.moveView;
    } else if (startDrag(_touchedAt, data)) {
      _drag = _Drag.item;
    } else if (_zoomedView == null) {
      // Next to a dot, a finger is not meant to change the floor.
      _drag = openRoom(data) == null ? _Drag.changeFloor : null;
    } else {
      final swipes =
          !changesRooms && survey.floors.length > 1 && _isVisible(data.rooms);
      _drag = swipes ? _Drag.changeFloor : _Drag.moveView;
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details, FloorData data) {
    switch (_drag) {
      case null:
        break;
      case _Drag.item:
        updateDrag(details.localFocalPoint);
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
    }
  }

  void _onScaleEnd(ScaleEndDetails details, FloorData data) {
    final drag = _drag;
    _drag = null;
    // Another finger came down: the user wants to zoom.
    final goesOn = details.pointerCount > 0;

    switch (drag) {
      case null:
        break;
      case _Drag.item:
        endDrag(goesOn: goesOn);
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
          stepFloor(step);
        } else {
          _slideBack();
        }
    }
  }

  // ── Floors ──

  SurveyFloor floorOf(SurveyState survey) =>
      survey.floors.firstWhere((f) => f.level == survey.floor);

  /// The floor above (1) or below (-1). Null when there is none.
  SurveyFloor? _neighbor(int step) {
    final floors = survey.floors;
    final index = floors.indexOf(floorOf(survey)) + step;
    return index < 0 || index >= floors.length ? null : floors[index];
  }

  void stepFloor(int step) {
    final floor = _neighbor(step);
    if (floor != null) showFloor(floor);
  }

  void showFloor(SurveyFloor floor) {
    final before = survey.floor;
    if (floor.level == before) return;
    controller.showFloor(floor.level);
    forgetFloor();
    // The next one comes in from the side of its arrow.
    _slide.value = _size.width * (floor.level > before ? 0.5 : -0.5);
    _slideBack();
  }

  /// Bring the plan back to its place.
  void _slideBack() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = 0;
    } else {
      _slide.animateTo(0, duration: _quick, curve: Curves.easeOut);
    }
  }

  /// Start again with what is on the current floor.
  void forgetFloor() {
    setState(() {
      onFloorChanged();
      _colors = null;
      _colorsFor = null;
      showWholePlan();
    });
  }
}
