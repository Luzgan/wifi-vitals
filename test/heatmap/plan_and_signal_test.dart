import 'dart:ui' show Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/data/models/wifi_info.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/data/services/floor_plan.dart';
import 'package:wifi_measure/features/heatmap/data/services/signal_map.dart';
import 'package:wifi_measure/features/heatmap/data/services/spot_reading.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/map_view.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/name_dialogs.dart';

Room _room(String name, double left, double bottom, double width,
        double height) =>
    Room(
      mapId: 's',
      floor: 0,
      name: name,
      left: left,
      bottom: bottom,
      width: width,
      height: height,
    );

HeatmapPoint _at(double x, double y, [int rssi = -50]) => HeatmapPoint(
      sessionId: 's',
      x: x,
      y: y,
      rssi: rssi,
      ssid: '',
      bssid: '',
      frequency: 0,
      timestamp: DateTime(2026),
    );

double _length(List<Wall> walls) => walls.fold(
    0, (sum, w) => sum + (Offset(w.x1, w.y1) - Offset(w.x2, w.y2)).distance);

void main() {
  group('walls', () {
    test('one room has four', () {
      final walls = wallsOf([_room('Kitchen', 0, 0, 4, 3)]);
      expect(walls, hasLength(4));
      expect(_length(walls), 14);
    });

    test('two rooms next to each other have one between them', () {
      final walls =
          wallsOf([_room('Kitchen', 0, 0, 4, 3), _room('Hall', 4, 0, 2, 3)]);
      expect(wallsBetween(1, 1, 5, 1, walls), 1);
      expect(wallsBetween(1, 1, 3, 2, walls), 0);
    });

    test('a way through three rooms crosses two', () {
      final walls = wallsOf([
        _room('A', 0, 0, 3, 3),
        _room('B', 3, 0, 3, 3),
        _room('C', 6, 0, 3, 3),
      ]);
      expect(wallsBetween(1, 1, 8, 2, walls), 2);
      expect(wallsBetween(1, 1, 8, 8, walls), greaterThanOrEqualTo(1));
    });

    test('boxes with the same name are one room without a wall inside', () {
      final walls = wallsOf([
        _room('Living room', 0, 0, 6, 3),
        _room('living room', 0, 3, 2, 3),
      ]);
      expect(wallsBetween(1, 1, 1, 5, walls), 0);
      // The outline of the L: 6 + 3 + 4 + 3 + 2 + 6.
      expect(_length(walls), 24);
    });

    test('the same name far apart stays two rooms', () {
      final boxes = [
        _room('Bedroom', 0, 0, 3, 3),
        _room('Hall', 3, 0, 1, 3),
        _room('Bedroom', 4, 0, 3, 3),
      ];
      expect(joinRooms(boxes), hasLength(3));
      expect(wallsBetween(1, 1, 6, 1, wallsOf(boxes)), 2);
    });

    test('rooms that meet only in a corner do not touch', () {
      expect(_room('A', 0, 0, 2, 2).touches(_room('B', 2, 2, 2, 2)), isFalse);
      expect(_room('A', 0, 0, 2, 2).touches(_room('B', 2, 1, 2, 2)), isTrue);
    });

    test('a box in the middle joins the ones on both sides', () {
      final boxes = [
        _room('L', 0, 0, 2, 2),
        _room('L', 4, 0, 2, 2),
        _room('L', 2, 0, 2, 2),
      ];
      expect(joinRooms(boxes).single, hasLength(3));
    });

    test('rooms keep the order in which they were begun', () {
      final boxes = [
        _room('Living room', 0, 0, 4, 4),
        _room('Kitchen', 4, 0, 3, 4),
        _room('Living room', 0, 4, 2, 2),
      ];
      expect(joinRooms(boxes).map((r) => r.first.name),
          ['Living room', 'Kitchen']);
    });
  });

  test('a taken room name is suggested with a number', () {
    final names = suggestedRoomNames([
      _room('Bedroom', 0, 0, 3, 3),
      _room('bedroom 2', 3, 0, 3, 3),
      _room('Kitchen', 6, 0, 3, 3),
    ]);
    expect(names, containsAll(['Living room', 'Bedroom 3', 'Kitchen 2']));
  });

  test('floors have sensible names', () {
    expect([-2, -1, 0, 1, 2, 3, 4, 11, 22, 112].map(SurveyFloor.defaultName), [
      'Basement 2',
      'Basement',
      'Ground floor',
      '1st floor',
      '2nd floor',
      '3rd floor',
      '4th floor',
      '11th floor',
      '22nd floor',
      '112th floor',
    ]);
  });

  group('signal', () {
    test('nothing in, nothing out', () {
      expect(SignalSpread.compute([]).isEmpty, isTrue);
    });

    test('is solid near a reading and fades to nothing', () {
      final map = SignalSpread.compute([_at(0, 0, -60)]);
      expect(map.opacityAt(0.1, 0.1), 1);
      expect(map.opacityAt(1.3, 0.1), 1);
      expect(map.opacityAt(3.1, 0.1), closeTo(0.55, 0.02));
      expect(map.opacityAt(4.6, 0.1), closeTo(0.03, 0.02));
      expect(map.opacityAt(4, 4), 0);
      expect(map.signalAt(3.1, 0.1), closeTo(-60, 1e-9));
      expect(map.signalAt(4, 4), isNull);
      expect(map.signalAt(50, 50), isNull);
    });

    test('a wall makes the other side fainter', () {
      final open = SignalSpread.compute([_at(2, 2)]);
      final walls = wallsOf([_room('A', 0, 0, 3, 4), _room('B', 3, 0, 4, 4)]);
      final closed = SignalSpread.compute([_at(2, 2)], walls: walls);
      expect(closed.opacityAt(2.1, 3.1), open.opacityAt(2.1, 3.1));
      expect(open.opacityAt(4.1, 2.1), greaterThan(0.75));
      expect(closed.opacityAt(4.1, 2.1), lessThan(0.3));
      expect(closed.opacityAt(6.1, 2.1), 0);
    });

    test('changes evenly from one reading to the next', () {
      final map = SignalSpread.compute([_at(0, 0, -42), _at(4, 0, -80)]);
      expect(map.signalAt(0.1, 0.1), closeTo(-42, 4));
      expect(map.signalAt(1.1, 0.1), closeTo(-52, 2));
      expect(map.signalAt(2.1, 0.1), closeTo(-61, 2));
      expect(map.signalAt(3.1, 0.1), closeTo(-71, 2));
      expect(map.signalAt(3.9, 0.1), closeTo(-80, 4));
      for (var x = 0.1; x < 3.5; x += 0.25) {
        final step = map.signalAt(x, 0.1)! - map.signalAt(x + 0.25, 0.1)!;
        expect(step, inInclusiveRange(1, 3.5));
      }
    });

    test('the colors do not jump at a wall', () {
      final walls = wallsOf([_room('A', 0, 0, 3, 4), _room('B', 3, 0, 3, 4)]);
      final map = SignalSpread.compute(
          [_at(1.5, 2, -40), _at(4.5, 2, -80)],
          walls: walls);
      expect(map.signalAt(2.9, 2.1)! - map.signalAt(3.1, 2.1)!, lessThan(5));
      expect(map.signalAt(2.9, 2.1), closeTo(-60, 4));
    });

    test('stays close to every reading and between all of them', () {
      final points = [
        _at(1.2, 3, -40),
        _at(3.8, 1, -52),
        _at(3.7, 5.5, -55),
        _at(6, 5.3, -66),
        _at(8.2, 6, -78),
        _at(7, 3.2, -74),
        _at(6.2, 1.2, -62),
        _at(8.2, 1, -71),
      ];
      final map = SignalSpread.compute(points);
      for (final p in points) {
        expect(map.signalAt(p.x, p.y), closeTo(p.rssi, 3));
      }
      for (final signal in map.signal.where((s) => !s.isNaN)) {
        expect(signal, inInclusiveRange(-78, -40));
      }
    });

    test('two readings on the same spot are averaged', () {
      final map = SignalSpread.compute(
          [_at(1, 2, -50), _at(1, 2, -60), _at(5, 2, -70)]);
      expect(map.signalAt(1.1, 2.1), closeTo(-55, 1.5));
      final same = SignalSpread.compute([_at(1, 2, -50), _at(1, 2, -60)]);
      expect(same.signalAt(1.1, 2.1), closeTo(-55, 0.1));
    });

    test('an old survey with very many readings', () {
      final points = [
        for (var i = 0; i < 3000; i++)
          _at((i % 60) * 0.7, (i ~/ 60) * 0.7, -40 - (i % 60) ~/ 2),
      ];
      final time = Stopwatch()..start();
      final map = SignalSpread.compute(points);
      expect(time.elapsedMilliseconds, lessThan(3000));
      expect(map.signalAt(7, 7), closeTo(-45, 3));
      expect(map.signalAt(35, 20), closeTo(-65, 3));
    });

    test('a huge plan gets larger squares, not more of them', () {
      final map = SignalSpread.compute([_at(0, 0), _at(1000, 10)]);
      expect(map.columns, lessThanOrEqualTo(400));
    });
  });

  group('reading of one place', () {
    WifiInfo wifi(int rssi) =>
        WifiInfo(ssid: 'Home', bssid: 'aa', rssi: rssi, frequency: 5180);
    HeatmapPoint average(List<WifiInfo?> readings) => SpotReading.average(
          readings,
          sessionId: 's',
          floor: 1,
          x: 2,
          y: 3,
          timestamp: DateTime(2026),
        );

    test('is the average', () {
      final point = average([wifi(-50), wifi(-52), wifi(-60)]);
      expect(point.rssi, -54);
      expect((point.floor, point.x, point.y), (1, 2.0, 3.0));
      expect(point.connected, isTrue);
    });

    test('a short loss does not count', () {
      expect(average([wifi(-80), null, wifi(-84)]).rssi, -82);
    });

    test('mostly without WiFi is a place without WiFi', () {
      final point = average([null, wifi(-88), null]);
      expect(point.connected, isFalse);
      expect(average([null, null]).connected, isFalse);
    });
  });

  group('view of the plan', () {
    const size = Size(360, 500);

    test('shows everything, in the middle', () {
      final view = MapView.fit(
          (left: -2, bottom: 1, right: 10, top: 9), size);
      for (final (x, y) in [(-2.0, 1.0), (10.0, 9.0)]) {
        final at = view.toCanvas(x, y);
        expect(at.dx, inInclusiveRange(0, size.width));
        expect(at.dy, inInclusiveRange(0, size.height));
      }
      expect((view.toCanvas(4, 5) - const Offset(180, 250)).distance,
          lessThan(1e-9));
    });

    test('shows everything of a very large building', () {
      final view = MapView.fit(
          (left: 0, bottom: 0, right: 300, top: 20), size);
      expect(view.toCanvas(0, 0).dx, greaterThanOrEqualTo(0));
      expect(view.toCanvas(300, 0).dx, lessThanOrEqualTo(size.width));
      // Pinching out has a limit, but never makes it larger.
      expect(view.zoomed(0.5, Offset.zero, smallest: 0.8).scale, 0.8);
      expect(view.zoomed(0.5, Offset.zero, smallest: 5).scale, view.scale);
    });

    test('a small plan is not blown up', () {
      final view = MapView.fit(
          (left: 0, bottom: 0, right: 3, top: 3), size,
          margin: 50, minWidth: 9.5);
      expect(view.scale, closeTo(size.width / 9.5, 1e-9));
    });

    test('comes closer to a small room, but shows all of it', () {
      const building = (left: 0.0, bottom: 0.0, right: 60.0, top: 40.0);
      const room = (left: 50.0, bottom: 30.0, right: 53.0, top: 32.0);
      final view = MapView.fit(building, size)
          .closerTo(room, size, shortest: 84, margin: 40);
      expect(view.scale, closeTo(42, 1e-9));
      expect((view.toCanvas(51.5, 31) - const Offset(180, 250)).distance,
          lessThan(1e-9));
      // A long corridor cannot be shown that large.
      const corridor = (left: 0.0, bottom: 0.0, right: 60.0, top: 2.0);
      final long = MapView.fit(building, size)
          .closerTo(corridor, size, shortest: 84, margin: 40);
      expect(long.toCanvas(0, 0).dx, greaterThanOrEqualTo(0));
      expect(long.toCanvas(60, 0).dx, lessThanOrEqualTo(360));
      // Close enough already.
      final near = MapView.fit(room, size);
      expect(near.closerTo(room, size, shortest: 84, margin: 40), near);
    });

    test('up on the plan is up on the screen', () {
      final view = MapView.fit(MapView.emptyPlan, size);
      expect(view.toCanvas(0, 5).dy, lessThan(view.toCanvas(0, 1).dy));
    });

    test('a tap finds its place again after zooming and moving', () {
      final view = MapView.fit(MapView.emptyPlan, size)
          .zoomed(2.5, const Offset(100, 90))
          .moved(const Offset(-30, 12));
      final place = view.toPlan(const Offset(77, 123));
      final back = view.toCanvas(place.dx, place.dy);
      expect((back - const Offset(77, 123)).distance, lessThan(1e-9));
    });

    test('zooming keeps the place between the fingers', () {
      final view = MapView.fit(MapView.emptyPlan, size);
      const focus = Offset(120, 300);
      expect(
          (view.zoomed(3, focus).toPlan(focus) - view.toPlan(focus)).distance,
          lessThan(1e-9));
    });
  });
}
