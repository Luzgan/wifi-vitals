import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models/heatmap_point.dart';
import '../data/models/room.dart';
import '../data/models/survey_floor.dart';
import '../data/services/floor_plan.dart';
import '../data/services/spot_reading.dart';
import '../providers/survey_controller.dart';
import 'widgets/floor_painter.dart';
import 'widgets/map_view.dart';
import 'widgets/name_dialogs.dart';
import 'widgets/signal_color.dart';
import 'widgets/signal_image.dart';
import 'widgets/survey_floor_data.dart';
import 'widgets/survey_image.dart';
import 'widgets/survey_parts.dart';

enum _Mode { draw, measure }

/// What a finger does to a room.
enum _Drag { create, move, resize }

/// A survey of one home: draw its floors and rooms, tap where you stand to
/// measure, and see the signal spread from the measured places.
class SurveyScreen extends ConsumerStatefulWidget {
  final String sessionId;
  const SurveyScreen({super.key, required this.sessionId});

  @override
  ConsumerState<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends ConsumerState<SurveyScreen>
    with WidgetsBindingObserver {
  static const _smallestRoom = 1.0; // m

  /// How close a finger has to be, in pixels.
  static const _touch = 24.0;

  /// Null until the survey is loaded.
  _Mode? _mode;

  /// Null means that it has to be fitted to what is drawn.
  MapView? _view;
  Size _size = Size.zero;

  int? _roomId;
  int? _pointId;

  // ── Drawing ──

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
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

    final mode = _mode ??= survey.rooms.isEmpty && survey.points.isEmpty
        ? _Mode.draw
        : _Mode.measure;
    return Scaffold(
      backgroundColor: Colors.white,
      // The keyboard covers the plan instead of squeezing it.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(survey),
            FloorTabs(
              floors: survey.floors,
              selected: survey.floor,
              onSelected: _showFloor,
              onEdit: _changeFloor,
              onAdd: _addFloor,
            ),
            Expanded(
              child: ColoredBox(
                color: const Color(0xFFF0F1F5),
                child: ClipRect(child: _buildMap(survey, mode)),
              ),
            ),
            _buildPanel(survey, mode),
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
          icon: const Icon(Icons.arrow_back_rounded, color: mapInk),
        ),
        Expanded(
          child: GestureDetector(
            onTap: _rename,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      survey.session!.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: mapInk,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.edit_rounded,
                      size: 14, color: mapInk.withValues(alpha: 0.3)),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: () => setState(() => _view = null),
          tooltip: 'Show everything',
          icon: Icon(Icons.fit_screen_rounded,
              size: 22, color: mapInk.withValues(alpha: 0.5)),
        ),
        IconButton(
          onPressed: survey.rooms.isEmpty && survey.points.isEmpty
              ? null
              : () => _share(survey),
          tooltip: 'Share as a picture',
          icon: const Icon(Icons.share_rounded, size: 20),
          color: mapInk.withValues(alpha: 0.5),
        ),
      ],
    );
  }

  // ── Map ──

  Widget _buildMap(SurveyState survey, _Mode mode) {
    final data = _dataOf(survey);
    return LayoutBuilder(builder: (context, constraints) {
      if (_size != constraints.biggest) {
        _size = constraints.biggest;
        _view = null;
      }
      final view =
          _view ??= MapView.fit(data.bounds ?? MapView.emptyPlan, _size);

      final selected = mode == _Mode.draw
          ? data.rooms.where((r) => r.id == _roomId).firstOrNull
          : null;
      // A room that is being changed is drawn by the overlay only.
      final before = _roomBefore;
      final rooms = before == null
          ? data.rooms
          : data.rooms.where((r) => r.id != before.id).toList();
      final measuring = survey.measuring;

      return Listener(
        onPointerDown: (event) => _touchedAt = event.localPosition,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _onTap(details.localPosition, data, mode),
          onScaleStart: (details) => _onScaleStart(details, data, mode),
          onScaleUpdate: _onScaleUpdate,
          onScaleEnd: _onScaleEnd,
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
                    showGrid: mode == _Mode.draw,
                    selectedPoint: _pointId,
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
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  void _onTap(Offset at, FloorData data, _Mode mode) {
    final view = _view!;
    final place = view.toPlan(at);

    if (mode == _Mode.draw) {
      // The smallest room under the finger, so that one drawn inside another
      // can be reached.
      final under = data.rooms
          .where((r) => r.contains(place.dx, place.dy))
          .toList()
        ..sort((a, b) => a.area.compareTo(b.area));
      setState(() => _roomId = under.firstOrNull?.id);
      return;
    }

    int? closest;
    var distance = _touch;
    for (final point in data.points) {
      final d = (view.toCanvas(point.x, point.y) - at).distance;
      if (d < distance) {
        closest = point.id;
        distance = d;
      }
    }
    if (closest != null) {
      _survey.cancelMeasuring();
      setState(() => _pointId = closest == _pointId ? null : closest);
    } else {
      _measure(place);
    }
  }

  Future<void> _measure(Offset place) async {
    setState(() => _pointId = null);
    unawaited(HapticFeedback.selectionClick());
    final point = await _survey.measure(place.dx, place.dy);
    if (point == null || !mounted) return;
    // Can be felt without looking at the screen.
    unawaited(HapticFeedback.heavyImpact());
    setState(() => _pointId = point.id);
  }

  void _onScaleStart(ScaleStartDetails details, FloorData data, _Mode mode) {
    _lastZoom = 1;
    if (mode != _Mode.draw || details.pointerCount > 1) return;

    final from = _view!.toPlan(_touchedAt);
    final room = data.rooms.where((r) => r.id == _roomId).firstOrNull;
    final fixedCorner = room == null ? null : _cornerAcross(room, from);

    setState(() {
      if (room != null && fixedCorner != null) {
        _drag = _Drag.resize;
        _dragFrom = fixedCorner;
        _dragRoom = _roomBefore = room;
      } else if (room != null && room.contains(from.dx, from.dy)) {
        _drag = _Drag.move;
        _dragFrom = from;
        _dragRoom = _roomBefore = room;
      } else {
        _drag = _Drag.create;
        _dragFrom = Offset(_snap(from.dx), _snap(from.dy));
      }
    });
  }

  /// When [place] is on a corner of [room], the corner across from it.
  Offset? _cornerAcross(Room room, Offset place) {
    final reach = _touch / _view!.scale;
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
    if (_drag == null) {
      final factor = details.scale / _lastZoom;
      _lastZoom = details.scale;
      setState(() => _view = _view!
          .moved(details.focalPointDelta)
          .zoomed(factor, details.localFocalPoint));
      return;
    }

    final to = _view!.toPlan(details.localFocalPoint);
    final before = _roomBefore;
    if (_drag == _Drag.move) {
      setState(() => _dragRoom = before!.copyWith(
            left: _snap(before.left + to.dx - _dragFrom.dx),
            bottom: _snap(before.bottom + to.dy - _dragFrom.dy),
          ));
      return;
    }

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

  void _onScaleEnd(ScaleEndDetails details) {
    final drag = _drag;
    if (drag == null) return;
    final room = _dragRoom;
    setState(() {
      _drag = null;
      _dragRoom = null;
      _roomBefore = null;
    });
    // Another finger came down: the user wants to zoom, not to draw.
    if (details.pointerCount > 0 || room == null) return;

    if (drag == _Drag.create) {
      _createRoom(room);
    } else {
      _survey.updateRoom(room);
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

  void _forgetSelection() {
    _roomId = null;
    _pointId = null;
    _colors = null;
    _colorsFor = null;
  }

  void _showFloor(SurveyFloor floor) {
    _survey.showFloor(floor.level);
    setState(_forgetSelection);
  }

  Future<void> _addFloor() async {
    final above = await choose<bool>(
      context,
      title: 'Add a floor',
      text: 'Is it above or below the floors you have?',
      options: [('Below', false, false), ('Above', true, false)],
    );
    if (above == null || !mounted) return;
    await _survey.addFloor(above: above);
    if (!mounted) return;
    setState(() {
      _forgetSelection();
      _mode = _Mode.draw;
    });
  }

  Future<void> _changeFloor(SurveyFloor floor) async {
    final delete = _state.floors.length < 2
        ? false
        : await choose<bool>(
            context,
            title: floor.name,
            options: [('Delete', true, true), ('Rename', false, false)],
          );
    if (delete == null || !mounted) return;
    if (!delete) {
      final name = await askName(context,
          title: 'Name of the floor', current: floor.name);
      if (name != null) await _survey.renameFloor(floor.level, name);
      return;
    }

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
    if (mounted) setState(_forgetSelection);
  }

  // ── Panel below the map ──

  Widget _buildPanel(SurveyState survey, _Mode mode) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        children: [
          // Fixed, so that the map keeps its size whatever is shown here.
          SizedBox(
            height: 76,
            child: mode == _Mode.draw
                ? _buildDrawTools(survey)
                : _buildMeasureTools(survey),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ModeButton(
                  label: 'Draw rooms',
                  icon: Icons.dashboard_customize_outlined,
                  selected: mode == _Mode.draw,
                  onTap: () => _setMode(_Mode.draw),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ModeButton(
                  label: 'Measure',
                  icon: Icons.wifi_find_rounded,
                  selected: mode == _Mode.measure,
                  onTap: () => _setMode(_Mode.measure),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _setMode(_Mode mode) {
    _survey.cancelMeasuring();
    setState(() {
      _mode = mode;
      _roomId = null;
      _pointId = null;
    });
  }

  Widget _buildDrawTools(SurveyState survey) {
    final rooms = survey.roomsOn(survey.floor);
    final room = rooms.where((r) => r.id == _roomId).firstOrNull;
    if (room != null) {
      return PanelSelection(
        title: room.name.isEmpty ? 'Room' : room.name,
        detail: roomSize(room),
        actions: [
          ('Name', () => _nameRoom(room), false),
          ('Delete', () => _deleteRoom(room), true),
        ],
      );
    }
    return rooms.isEmpty
        ? const PanelHint(
            'Draw your first room',
            'Drag from one corner to the other. One square is 1 meter. '
                'It does not have to be exact.',
          )
        : const PanelHint(
            'Drag to draw the next room',
            'Tap a room to move, resize or name it. Zoom with two fingers.',
          );
  }

  Widget _buildMeasureTools(SurveyState survey) {
    final measuring = survey.measuring;
    if (measuring != null) {
      final left = SpotReading.total - measuring.elapsed;
      return PanelSelection(
        title: 'Stay on this spot',
        detail: '${(left.inMilliseconds / 1000).ceil()} s',
        actions: [('Cancel', _survey.cancelMeasuring, true)],
      );
    }

    final points = survey.pointsOn(survey.floor);
    final point = points.where((p) => p.id == _pointId).firstOrNull;
    if (point != null) {
      return PanelSelection(
        title: point.connected ? '${point.rssi} dBm' : 'No WiFi',
        color: pointColor(point),
        actions: [
          ('Measure again', () => _measureAgain(point), false),
          ('Delete', () => _survey.deletePoint(point.id!), true),
        ],
      );
    }

    if (points.isEmpty) {
      return const PanelHint(
        'Tap where you stand',
        'Then stay there for 6 seconds. The phone vibrates when it is done.',
      );
    }
    final missing = roomsWithoutReading(survey.roomsOn(survey.floor), points);
    return PanelLegend(
      missing.isEmpty
          ? 'Tap where you stand. Faded areas need a measurement.'
          : 'Not measured yet: ${missing.join(', ')}',
    );
  }

  void _measureAgain(HeatmapPoint point) {
    _survey.deletePoint(point.id!);
    _measure(Offset(point.x, point.y));
  }

  // ── Survey ──

  Future<void> _rename() async {
    final name = await askName(context,
        title: 'Name of the survey', current: _state.session!.name);
    if (name != null) await _survey.rename(name);
  }

  Future<void> _share(SurveyState survey) async {
    try {
      final image = await renderSurveyImage(survey);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) return;

      final folder = await getTemporaryDirectory();
      final now = DateTime.now().millisecondsSinceEpoch;
      final file = File('${folder.path}/heatmap_$now.png');
      await file.writeAsBytes(bytes.buffer.asUint8List());
      await Share.shareXFiles([XFile(file.path)],
          text: 'WiFi heatmap: ${survey.session!.name}');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('The picture could not be shared: $e')));
    }
  }
}
