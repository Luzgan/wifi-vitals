import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/data/services/floor_plan.dart';
import 'package:wifi_measure/features/heatmap/data/services/signal_map.dart';
import 'package:wifi_measure/features/heatmap/data/services/survey_guide.dart';

int _id = 0;

/// A room of 3 x 3 m, the n-th in a row.
Room _room(String name, int n, {int floor = 0}) => Room(
      id: ++_id,
      sessionId: 's',
      floor: floor,
      name: name,
      left: n * 3,
      bottom: 0,
      width: 3,
      height: 3,
    );

/// A reading in the middle of the n-th room.
HeatmapPoint _in(int n, {int floor = 0, int rssi = -50}) => HeatmapPoint(
      sessionId: 's',
      floor: floor,
      x: n * 3 + 1.5,
      y: 1.5,
      rssi: rssi,
      ssid: '',
      bssid: '',
      frequency: 5180,
      timestamp: DateTime(2026),
    );

List<SurveyFloor> _floors(List<int> levels) =>
    [for (final level in levels) SurveyFloor.named('s', level)];

String _next(SurveyGuide guide) => switch (guide.next) {
      NextRoom(:final room) => room.first.name,
      NextFloor(:final floor) => floor.name,
      ShowResult() => 'result',
    };

void main() {
  final flat = [_room('A', 0), _room('B', 1), _room('C', 2)];
  SurveyGuide inFlat(List<HeatmapPoint> points,
          {int? here, bool outside = false, Set<int> skipped = const {}}) =>
      SurveyGuide.of(
        floors: _floors([0]),
        boxes: flat,
        points: points,
        floor: 0,
        hereId: here == null ? null : flat[here].id,
        outside: outside,
        skippedRooms: {for (final n in skipped) flat[n].id!},
      );

  group('what comes next', () {
    test('begins with the first room that has no reading', () {
      expect(inFlat([]).here!.first.name, 'A');
      final guide = inFlat([_in(0)]);
      expect(guide.here!.first.name, 'B');
      expect(guide.number, 2);
      expect(_next(guide), 'C');
    });

    test('a reading does not send anybody on', () {
      final guide = inFlat([_in(0), _in(0)], here: 0);
      expect(guide.here!.first.name, 'A');
      expect(guide.readings, 2);
      expect(_next(guide), 'B');
    });

    test('goes back to a room that was passed over', () {
      expect(_next(inFlat([_in(1)], here: 2)), 'A');
    });

    test('ends when the only room left is the one the user is in', () {
      expect(_next(inFlat([_in(0), _in(1)], here: 2)), 'result');
      expect(_next(inFlat([_in(0), _in(1), _in(2)], here: 0)), 'result');
    });

    test('does not go in circles between rooms that were skipped', () {
      expect(_next(inFlat([_in(0)], here: 1)), 'C');
      expect(_next(inFlat([_in(0)], here: 2, skipped: {1})), 'result');
    });

    test('outside of all rooms, the next one is the first to measure', () {
      final guide = inFlat([_in(0)], outside: true);
      expect(guide.here, isNull);
      expect(_next(guide), 'B');
    });
  });

  group('floors', () {
    final house = [
      _room('Cellar', 0, floor: -1),
      _room('Hall', 0),
      _room('Attic', 0, floor: 2),
    ];
    String next(int floor, List<HeatmapPoint> points,
            {List<int> levels = const [-1, 0, 2], Set<int> skipped = const {}}) =>
        _next(SurveyGuide.of(
          floors: _floors(levels),
          boxes: house,
          points: points,
          floor: floor,
          skippedFloors: skipped,
        ));

    test('go up first, then to the lowest that is open', () {
      expect(next(0, [_in(0)]), '2nd floor');
      expect(next(0, [_in(0), _in(0, floor: 2)]), 'Basement');
      expect(next(2, [_in(0, floor: 2)]), 'Basement');
    });

    test('one without rooms is offered until it was looked at', () {
      final all = [_in(0), _in(0, floor: 2), _in(0, floor: -1)];
      expect(next(0, all, levels: [-1, 0, 1, 2]), '1st floor');
      expect(next(0, all, levels: [-1, 0, 1, 2], skipped: {1}), 'result');
    });

    test('a floor without rooms has nobody in a room', () {
      final guide = SurveyGuide.of(
          floors: _floors([0, 1]), boxes: flat, points: [], floor: 1);
      expect(guide.here, isNull);
      expect(guide.rooms, isEmpty);
    });
  });

  test('a room is covered when hardly any of it is pale', () {
    final hall = [
      Room(
          id: 90,
          sessionId: 's',
          floor: 0,
          name: 'Hall',
          left: 0,
          bottom: 0,
          width: 12,
          height: 3),
    ];
    bool covered(List<int> places) => isCovered(
        hall,
        SignalSpread.compute([for (final n in places) _in(n)],
            walls: wallsOf(hall)));
    expect(covered([]), isFalse);
    expect(covered([0]), isFalse);
    expect(covered([0, 3]), isFalse);
    expect(covered([0, 2, 3]), isTrue);
    // A small room needs one place.
    final small = [_room('B', 0)];
    expect(isCovered(small, SignalSpread.compute([_in(0)])), isTrue);
  });

  group('the result', () {
    SurveyResult of(List<HeatmapPoint> points) => SurveyResult.of(
        floors: _floors([0, 1]),
        boxes: [...flat, _room('Office', 0, floor: 1)],
        points: points);

    test('names the weakest place and what is missing', () {
      final result = of([_in(0, rssi: -60), _in(1, rssi: -83)]);
      expect(result.weakestRoom!.name, 'B');
      expect(result.weakestFloor!.level, 0);
      expect(result.missing.map((r) => r.first.name), ['C', 'Office']);
      expect(result.isComplete, isFalse);
    });

    test('a place without WiFi is the weakest', () {
      final result = of([
        _in(0, rssi: -89),
        HeatmapPoint.noConnection(
            sessionId: 's', x: 1, y: 1, floor: 1, timestamp: DateTime(2026)),
      ]);
      expect(result.weakestRoom!.name, 'Office');
    });

    test('is complete with a reading in every room', () {
      expect(of([_in(0), _in(1), _in(2), _in(0, floor: 1)]).isComplete, isTrue);
      expect(of([]).isComplete, isFalse);
      expect(of([]).weakest, isNull);
    });
  });
}
