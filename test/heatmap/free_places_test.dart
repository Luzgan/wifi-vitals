import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/services/free_places.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/floor_painter.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/map_view.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/plus_buttons.dart';

Room _room(double left, double bottom, double width, double height,
        [String name = 'A']) =>
    Room(
        sessionId: 's',
        floor: 0,
        name: name,
        left: left,
        bottom: bottom,
        width: width,
        height: height);

(double, double, double, double) _box(FreePlace p) =>
    (p.left, p.bottom, p.width, p.height);

List<(double, double, double, double)> _at(
        List<Room> rooms, Room beside, WallSide side, {double clear = 1}) =>
    [
      for (final place in freePlaces(rooms, clear: clear))
        if (identical(place.beside, beside) && place.side == side) _box(place),
    ];

void main() {
  group('another room fits', () {
    test('on every side of a single one, as long as its wall', () {
      final room = _room(2, 3, 4, 5);
      List<(double, double, double, double)> at(WallSide side) =>
          _at([room], room, side);
      expect(at(WallSide.right), [(6.0, 3.0, 3.0, 5.0)]);
      expect(at(WallSide.left), [(-1.0, 3.0, 3.0, 5.0)]);
      expect(at(WallSide.above), [(2.0, 8.0, 4.0, 3.0)]);
      expect(at(WallSide.below), [(2.0, 0.0, 4.0, 3.0)]);
    });

    test('not where there is a room already', () {
      final a = _room(0, 0, 4, 4), b = _room(4, 0, 3, 4, 'B');
      expect(_at([a, b], a, WallSide.right), isEmpty);
      expect(_at([a, b], b, WallSide.left), isEmpty);
      expect(_at([a, b], b, WallSide.right), hasLength(1));
    });

    test('at the free part of a wall', () {
      final a = _room(0, 0, 4, 6), b = _room(4, 0, 3, 2, 'B');
      expect(_at([a, b], a, WallSide.right), [(4.0, 2.0, 3.0, 4.0)]);
      // Less than a meter is no room.
      final c = _room(4, 0, 3, 5.5, 'C');
      expect(_at([a, c], a, WallSide.right), isEmpty);
    });

    test('several times at a long wall', () {
      final corridor = _room(0, 0, 9, 2);
      expect(_at([corridor], corridor, WallSide.above),
          [(0.0, 2.0, 4.5, 3.0), (4.5, 2.0, 4.5, 3.0)]);
      final long = _room(0, 0, 80, 2);
      final above = _at([long], long, WallSide.above);
      expect(above.fold(0.0, (sum, box) => sum + box.$3), 80);
    });

    test('into a gap, but not into one that is too narrow', () {
      final a = _room(0, 0, 4, 4), b = _room(6, 0, 4, 4, 'B');
      expect(_at([a, b], a, WallSide.right), [(4.0, 0.0, 2.0, 4.0)]);
      final close = _room(4.5, 0, 4, 4, 'C');
      expect(_at([a, close], a, WallSide.right), isEmpty);
      expect(_at([a, b], a, WallSide.right, clear: 2.5), isEmpty);
    });

    test('at the last room first', () {
      final a = _room(0, 0, 4, 4), b = _room(4, 0, 3, 4, 'B');
      expect(freePlaces([a, b]).first.beside, same(b));
    });
  });

  group('the + buttons', () {
    const size = Size(360, 460);
    List<(Offset, FreePlace)> on(List<Room> rooms, MapBounds bounds) =>
        placePlusButtons(rooms,
            MapView.fit(bounds, size, margin: plusMargin, minWidth: 9.5), size);

    void checkSpace(List<(Offset, FreePlace)> buttons) {
      for (final (i, (at, _)) in buttons.indexed) {
        expect((Offset.zero & size).contains(at), isTrue);
        for (final (other, _) in buttons.skip(i + 1)) {
          expect((at - other).distance, greaterThanOrEqualTo(44));
        }
      }
    }

    test('are on all sides of the first room', () {
      final buttons = on(
          [_room(0, 0, 4, 4)], (left: 0, bottom: 0, right: 4, top: 4));
      expect(buttons, hasLength(4));
      checkSpace(buttons);
    });

    test('never get too close, also around 30 rooms and 80 meters', () {
      final office = [
        for (var i = 0; i < 30; i++)
          _room((i % 6) * 2.5, (i ~/ 6) * 2.0, 2.5, 2, 'Office $i'),
      ];
      final around = on(office, (left: 0, bottom: 0, right: 15, top: 10));
      expect(around.length, greaterThan(8));
      checkSpace(around);

      final corridor =
          on([_room(0, 0, 80, 2)], (left: 0, bottom: 0, right: 80, top: 2));
      expect(corridor, isNotEmpty);
      checkSpace(corridor);
    });
  });

  test('a new room gets the first free number', () {
    expect(newRoomName([]), 'Room 1');
    expect(newRoomName([_room(0, 0, 2, 2, 'Room 1'), _room(2, 0, 2, 2, 'Hall')]),
        'Room 2');
  });

  test('a word of a name is never broken', () {
    // Test text has letters as wide as they are high.
    expect(longestWord('Living room', 1), longestWord('Living', 1));
    expect(longestWord('Living', 2), greaterThan(longestWord('Living', 1)));
  });
}
