import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/signal_utils.dart';
import '../data/models/heatmap_point.dart';
import '../data/models/room.dart';
import '../data/services/survey_guide.dart';
import '../providers/heatmap_providers.dart';
import '../providers/survey_controller.dart';
import 'plan_screen.dart';
import 'router_placing.dart';
import 'widgets/floor_list.dart';
import 'widgets/router_pin.dart';
import 'widgets/survey_floor_data.dart';
import 'widgets/survey_parts.dart';
import 'widgets/survey_texts.dart';

/// One survey of a map: tap where you stand to measure, and see the signal
/// spread from the measured spots.
///
/// The panel at the bottom always says what to do next. It leads from room to
/// room, but only the user decides when to go on.
class SurveyScreen extends ConsumerStatefulWidget {
  final String mapId;
  final String sessionId;

  /// Whether to look at what was measured, instead of measuring right away.
  final bool viewing;

  /// Whether to ask where the router is before measuring.
  final bool asksForRouter;

  const SurveyScreen({
    super.key,
    required this.mapId,
    required this.sessionId,
    this.viewing = false,
    this.asksForRouter = false,
  });

  @override
  ConsumerState<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends PlanScreenState<SurveyScreen>
    with RouterPlacing, WidgetsBindingObserver {
  /// How close to a reading a finger has to be, in pixels.
  static const _touch = 26.0;

  /// Whether the survey is only looked at. A tap then measures nothing.
  late bool _viewing = widget.viewing;

  /// Whether the panel shows what the survey found out.
  late bool _finished = widget.viewing;

  /// A box of the room the user is in. Null for the first one to measure.
  int? _hereId;

  /// Whether the last tap was outside of all rooms.
  bool _outside = false;

  /// The reading that was just taken or tapped.
  int? _pointId;

  /// Readings taken since the survey was opened, to undo them.
  final _taken = <int>[];

  final _skippedRooms = <int>{};

  @override
  OpenPlan get plan => (mapId: widget.mapId, sessionId: widget.sessionId);

  @override
  bool get changesRooms => false;

  @override
  String titleOf(SurveyState survey) {
    if (!_viewing) return survey.map!.name;
    final at = survey.session!.createdAt;
    return isSameDay(at, DateTime.now())
        ? 'Today\'s survey'
        : 'Survey of ${dayText(at)}';
  }

  @override
  HeaderAction? headerAction(SurveyState survey) => isPlacing
      ? null
      : HeaderAction(
          'Router',
          icon: (size, color) => RouterIcon(size: size, color: color),
          onTap: placeRouters,
        );

  @override
  void initState() {
    super.initState();
    if (widget.asksForRouter) askForRouter();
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
    if (state == AppLifecycleState.hidden) controller.cancelMeasuring();
  }

  SurveyGuide _guide(SurveyState survey) => SurveyGuide.of(
        floors: survey.floors,
        boxes: survey.rooms,
        points: survey.points,
        floor: survey.floor,
        hereId: _hereId,
        outside: _outside,
        skippedRooms: _skippedRooms,
      );

  SurveyResult _result(SurveyState survey) => SurveyResult.of(
        floors: survey.floors,
        boxes: survey.rooms,
        points: survey.points,
      );

  @override
  Widget build(BuildContext context) {
    final survey = ref.watch(surveyProvider(plan));
    if (survey.loading) return const LoadingScreen();
    if (survey.map == null || survey.session == null) {
      return const MissingScreen('This survey does not exist');
    }
    return PopScope(
      canPop: !isPlacing && (_viewing || _result(survey).isComplete),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        isPlacing ? stopPlacing() : _askToLeave();
      },
      child: buildScreen(survey),
    );
  }

  // ── Leaving ──

  bool _asking = false;

  /// Going back finishes the survey, so ask before that.
  Future<void> _askToLeave() async {
    if (_asking) return;
    _asking = true;
    controller.cancelMeasuring();
    final result = _result(survey);
    final leaves = await choose<bool>(
      context,
      title: result.spots == 0 ? 'Leave this survey?' : 'Finish this survey?',
      text: result.spots == 0
          ? 'You haven\'t measured anything yet, so this survey won\'t be saved.'
          : 'You\'ve measured ${_howMuch(result)}. The survey is saved, and '
              'you can go on with it later.',
      options: [
        const Choice('Keep measuring', false, main: true),
        Choice(result.spots == 0 ? 'Leave' : 'Finish survey', true),
      ],
    );
    _asking = false;
    if (leaves == true && mounted) _leave();
  }

  static String _howMuch(SurveyResult result) => result.measuredRooms == 0
      ? spotsText(result.spots)
      : '${result.measuredRooms} of ${roomsText(result.rooms)}';

  void _leave() => Navigator.pop(context);

  Future<void> _delete() async {
    final sure = await choose<bool>(
      context,
      title: 'Delete this survey?',
      text: 'The map stays.',
      options: const [
        Choice('Cancel', false),
        Choice('Delete', true, takesAway: true),
      ],
    );
    if (sure != true) return;
    await ref.read(heatmapDatabaseProvider).deleteSession(widget.sessionId);
    if (mounted) _leave();
  }

  // ── Plan ──

  @override
  PlanMarks marksOf(SurveyState survey, FloorData data) {
    if (isPlacing) return routerMarks;
    final guide = _guide(survey);
    return PlanMarks(
      pointId: _pointId,
      room: _finished ? const [] : guide.here ?? const [],
      fillRoom: guide.readings == 0,
    );
  }

  @override
  void onTap(Offset at, FloorData data) {
    if (isPlacing) {
      tapRouter(at, data);
      return;
    }
    // Without anything on the plan, nobody can say where they are.
    if (_viewing || data.bounds == null) return;

    HeatmapPoint? closest;
    // On a plan that is far away, a spot next to a reading is still another
    // spot.
    var distance = (view.scale * 0.6).clamp(10.0, _touch);
    for (final point in data.points) {
      final d = (view.toCanvas(point.x, point.y) - at).distance;
      if (d < distance) {
        closest = point;
        distance = d;
      }
    }
    if (closest == null) {
      _measure(view.toPlan(at), data);
      return;
    }
    controller.cancelMeasuring();
    setState(() {
      _pointId = closest!.id;
      _goTo(roomAt(data, Offset(closest.x, closest.y)));
    });
  }

  /// The user is in [room], or outside of all rooms.
  void _goTo(Room? room) {
    _hereId = room?.id;
    _outside = room == null && survey.roomsOn(survey.floor).isNotEmpty;
    _finished = false;
  }

  Future<void> _measure(Offset place, FloorData data) async {
    setState(() {
      _pointId = null;
      _goTo(roomAt(data, place));
    });
    unawaited(HapticFeedback.selectionClick());
    final point = await controller.measure(place.dx, place.dy);
    if (point == null || !mounted) return;
    // Can be felt without looking at the screen.
    unawaited(HapticFeedback.heavyImpact());
    setState(() {
      _pointId = point.id;
      _taken.add(point.id!);
    });
  }

  // ── Floors ──

  @override
  void onFloorChanged() {
    if (isPlacing) return chooseRouter();
    _pointId = null;
    _hereId = null;
    _outside = false;
  }

  @override
  Future<void> openFloorList() async {
    controller.cancelMeasuring();
    final choice = await showFloorList(
      context,
      floors: survey.floors,
      selected: survey.floor,
      boxes: survey.rooms,
      points: survey.points,
    );
    if (choice case ShowFloor(:final floor) when mounted) showFloor(floor);
  }

  // ── Panel ──

  @override
  Widget buildPanel(SurveyState survey, FloorData data) {
    if (isPlacing) return buildRouterPanel(survey, data);
    if (survey.measuring != null) return _buildMeasuring(survey);
    if (_finished) return _buildResult(survey);

    final guide = _guide(survey);
    final point = data.points.where((p) => p.id == _pointId).firstOrNull;
    final noRooms = guide.rooms.isEmpty;
    return GuidePanel(
      title: _titleOf(guide),
      count: _countOf(guide),
      text: [
        if (point != null) '${_valueOf(point)}.',
        _hint(data, guide),
      ].join(' '),
      actions: [
        if (!noRooms || survey.rooms.isNotEmpty) _goOn(guide),
        if (noRooms)
          GuideAction('Back to the map', () => Navigator.maybePop(context),
              main: survey.rooms.isEmpty),
        if (point != null)
          _taken.lastOrNull == point.id
              ? GuideAction('Undo', _undo)
              : GuideAction('Delete', () => _deletePoint(point)),
      ],
    );
  }

  String _titleOf(SurveyGuide guide) => switch (guide.here) {
        final here? => nameOf(here.first),
        null when _outside => 'Outside your rooms',
        null => 'No rooms on this floor',
      };

  String? _countOf(SurveyGuide guide) => guide.here == null
      ? null
      : 'Room ${guide.number} of ${guide.rooms.length}';

  Widget _buildMeasuring(SurveyState survey) {
    final guide = _guide(survey);
    return GuidePanel(
      title: _titleOf(guide),
      count: _countOf(guide),
      text: 'Stay there. Your phone vibrates when it\'s done.',
      actions: [GuideAction('Cancel', controller.cancelMeasuring)],
    );
  }

  String _hint(FloorData data, SurveyGuide guide) {
    final here = guide.here;
    if (here == null) {
      if (_outside) return 'Tap in a room to measure there.';
      return data.bounds == null
          ? 'You can add some on the map.'
          : 'Tap where you stand to measure. You can add rooms on the map.';
    }
    if (guide.readings == 0) {
      return 'Stand anywhere in this room and tap that spot on the plan.';
    }
    return isCovered(here, data.signal)
        ? 'You\'ve covered this room. You can still measure more spots.'
        : 'Measure another spot where the color is still pale, or go on.';
  }

  Widget _buildResult(SurveyState survey) {
    final result = _result(survey);
    final missing = result.missing;
    final weakest = result.weakest;
    if (weakest == null) {
      return GuidePanel(
        title: 'Nothing measured yet',
        text: 'You skipped every room, so there is nothing to show.',
        actions: [
          GuideAction('Measure more', _measureMore, main: true),
          GuideAction('Leave', _leave),
        ],
      );
    }

    final more = GuideAction(
      _viewing && missing.isNotEmpty ? 'Go on measuring' : 'Measure more',
      _measureMore,
      main: _viewing && missing.isNotEmpty,
    );
    return GuidePanel(
      title: weakestText(result),
      count: signalText(weakest),
      text: [
        if (survey.floors.length > 1) '${result.weakestFloor?.name}.',
        '${progressText(result)}.',
        if (missing.length == 1)
          'Still missing: ${nameOf(missing.first.first)}.'
        else if (missing.isNotEmpty)
          'Still missing: ${nameOf(missing.first.first)} and '
              '${missing.length - 1} more.',
      ].join(' '),
      actions: _viewing
          ? [more, GuideAction('Delete survey', _delete)]
          : [GuideAction('Finish survey', _leave, main: true), more],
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
            bringIntoView(room);
          }),
          shortLabel: 'Next room',
          main: ready,
        );
      case NextFloor(:final floor):
        return GuideAction(
          'Next floor: ${floor.name}',
          () {
            leave();
            showFloor(floor);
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
            showWholePlan();
          }),
          main: ready,
        );
    }
  }

  /// Go on after the result, with the rooms that were skipped.
  void _measureMore() {
    setState(() {
      _viewing = false;
      _finished = false;
      _skippedRooms.clear();
      _hereId = null;
      _outside = false;
      _pointId = null;
    });
    final guide = _guide(survey);
    if (guide.next case NextFloor(:final floor)
        when guide.here == null || guide.readings > 0) {
      showFloor(floor);
    }
  }

  void _undo() {
    controller.deletePoint(_taken.removeLast());
    // The one before can be undone too, as long as it is in the same room.
    final before = survey
        .pointsOn(survey.floor)
        .where((p) => p.id == _taken.lastOrNull)
        .firstOrNull;
    final here = _guide(survey).here;
    final same =
        before != null && here != null && readingsIn(here, [before]) > 0;
    setState(() => _pointId = same ? before.id : null);
  }

  void _deletePoint(HeatmapPoint point) {
    _taken.remove(point.id);
    controller.deletePoint(point.id!);
    setState(() => _pointId = null);
  }

  /// A reading in words, like "-60 dBm, good".
  static String _valueOf(HeatmapPoint point) => point.connected
      ? '${point.rssi} dBm, '
          '${qualityLabel(rssiToQuality(point.rssi)).toLowerCase()}'
      : 'No WiFi here';
}
