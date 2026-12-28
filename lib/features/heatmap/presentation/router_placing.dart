import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/router_spot.dart';
import '../data/models/survey_floor.dart';
import '../providers/survey_controller.dart';
import 'plan_screen.dart';
import 'widgets/router_pin.dart';
import 'widgets/survey_floor_data.dart';
import 'widgets/survey_parts.dart';
import 'widgets/survey_texts.dart';

/// What is going on while routers are placed.
class _Placing {
  /// Whether the app asked for the router, and not the user for this.
  final bool asked;

  /// Whether the next tap adds another router.
  bool adding = false;

  /// Whether a tap is being stored.
  bool storing = false;

  /// Whether any router was added, moved or removed.
  bool changed = false;

  /// The router that a tap moves.
  int? routerId;

  /// The floor to go back to.
  int? floorBefore;

  _Placing({required this.asked});
}

/// Placing the routers of a survey on its plan. Until it is done, the plan and
/// the panel are only for that, and nothing is measured.
mixin RouterPlacing<T extends ConsumerStatefulWidget> on PlanScreenState<T> {
  /// How close to a pin a finger has to be, in pixels.
  static const _touch = 24.0;

  _Placing? _placing;

  /// The router under the finger.
  RouterSpot? _dragged;

  /// From the finger to the tip of the pin.
  Offset _grip = Offset.zero;

  bool get isPlacing => _placing != null;

  /// Begin the survey with the question where the router is.
  void askForRouter() => _placing = _Placing(asked: true);

  void placeRouters() {
    controller.cancelMeasuring();
    setState(() {
      _placing = _Placing(asked: false);
      chooseRouter();
    });
  }

  /// Go on with the survey, on the floor where it was.
  void _finish() {
    final before = _placing?.floorBefore;
    final floor = survey.floors.where((f) => f.level == before).firstOrNull;
    if (floor != null) showFloor(floor);
    setState(() => _placing = null);
  }

  /// Go one step back.
  void stopPlacing() => _placing!.adding ? _stopAdding() : _finish();

  void _stopAdding() => setState(() {
        _placing!.adding = false;
        chooseRouter();
      });

  /// Choose the first router on the floor, unless one there is chosen already.
  void chooseRouter() {
    if (_chosen == null) {
      _placing!.routerId = survey.routersOn(survey.floor).firstOrNull?.id;
    }
  }

  RouterSpot? get _chosen => survey
      .routersOn(survey.floor)
      .where((r) => r.id == _placing!.routerId)
      .firstOrNull;

  @override
  void showFloor(SurveyFloor floor) {
    _placing?.floorBefore ??= survey.floor;
    super.showFloor(floor);
  }

  // ── Plan ──

  PlanMarks get routerMarks => PlanMarks(
        routerId: _placing!.adding ? null : _placing!.routerId,
        draggedRouter: _dragged,
        routersOnTop: true,
      );

  RouterSpot? _routerAt(Offset at, FloorData data) {
    RouterSpot? closest;
    var distance = _touch;
    for (final router in data.routers) {
      final pin = RouterPin.at(view, router.x, router.y);
      final d = (pin.body.center - at).distance;
      if (d < distance) {
        closest = router;
        distance = d;
      }
    }
    return closest;
  }

  /// Without anything on the plan, nobody can say where a router is.
  bool _canPlace(FloorData data) =>
      data.bounds != null || data.routers.isNotEmpty;

  Future<void> tapRouter(Offset at, FloorData data) async {
    final placing = _placing!;
    if (placing.storing || !_canPlace(data)) return;
    unawaited(HapticFeedback.selectionClick());
    final touched = placing.adding ? null : _routerAt(at, data);
    if (touched != null) {
      setState(() => placing.routerId = touched.id);
      return;
    }

    placing.changed = true;
    final place = view.toPlan(at);
    final chosen = placing.adding ? null : _chosen;
    if (chosen != null) {
      await controller.moveRouter(chosen.copyWith(x: place.dx, y: place.dy));
      return;
    }
    placing.storing = true;
    final added = await controller.addRouter(place.dx, place.dy);
    if (!mounted) return;
    setState(() => placing
      ..storing = false
      ..adding = false
      ..routerId = added.id);
  }

  @override
  bool startDrag(Offset at, FloorData data) {
    final placing = _placing;
    if (placing == null || placing.adding) return false;
    final router = _routerAt(at, data);
    if (router == null) return false;
    _grip = view.toCanvas(router.x, router.y) - at;
    setState(() {
      placing.routerId = router.id;
      _dragged = router;
    });
    return true;
  }

  @override
  void updateDrag(Offset at) {
    final tip = at + _grip;
    // It stays on the screen, however far the finger goes.
    final place = view.toPlan(Offset(tip.dx.clamp(0, planSize.width),
        tip.dy.clamp(0, planSize.height)));
    setState(() =>
        _dragged = _dragged!.copyWith(x: place.dx, y: place.dy));
  }

  @override
  void endDrag({required bool goesOn}) {
    final router = _dragged;
    setState(() => _dragged = null);
    if (goesOn || router == null) return;
    _placing?.changed = true;
    unawaited(controller.moveRouter(router));
  }

  // ── Panel ──

  Widget buildRouterPanel(SurveyState survey, FloorData data) {
    final placing = _placing!;
    final routers = survey.routers;
    final done = GuideAction('Done', _finish, main: routers.isNotEmpty);
    final close = placing.adding
        ? GuideAction('Cancel', _stopAdding)
        : routers.isNotEmpty || placing.changed
            ? done
            : GuideAction(placing.asked ? 'Skip' : 'Cancel', _finish);

    if (!_canPlace(data)) {
      return GuidePanel(
        title: 'No rooms on this floor',
        text: 'Go to a floor with rooms to place your router.',
        actions: [close],
      );
    }
    if (placing.adding || routers.isEmpty) {
      return GuidePanel(
        title: placing.adding
            ? 'Where\'s the next one?'
            : 'Where\'s your router?',
        text: [
          'Tap its spot on the plan.',
          if (placing.adding && survey.floors.length > 1)
            'It can be on another floor too.',
          if (placing.asked && !placing.changed) 'You can also do this later.',
        ].join(' '),
        actions: [close],
      );
    }

    final router = _dragged ?? _chosen;
    if (router == null) {
      final several = routers.map((r) => r.floor).toSet().length > 1;
      return GuidePanel(
        title: 'No router on this floor',
        text: '${routers.length == 1 ? 'It\'s' : 'They\'re'} on '
            '${several ? 'other floors' : 'another floor'}. '
            'Tap a spot to add one here.',
        actions: [close],
      );
    }

    final room = roomAt(data, Offset(router.x, router.y));
    final number = routers.indexWhere((r) => r.id == router.id) + 1;
    return GuidePanel(
      title: routers.length == 1
          ? 'Router'
          : 'Router $number of ${routers.length}',
      count: room != null
          ? nameOf(room)
          : data.rooms.isEmpty
              ? null
              : 'Outside your rooms',
      text: data.routers.length > 1
          ? 'Tap another spot to move it, or tap another router to change that '
              'one.'
          : routers.length > 1
              ? 'Tap another spot to move it.'
              : 'Tap another spot to move it. If you have more than one, add '
                  'them all.',
      actions: [
        close,
        GuideAction('Remove', () => _remove(router)),
        GuideAction('Add another',
            () => setState(() => _placing!.adding = true)),
      ],
    );
  }

  void _remove(RouterSpot router) {
    controller.deleteRouter(router.id!);
    setState(() {
      _placing!.changed = true;
      chooseRouter();
    });
  }
}
