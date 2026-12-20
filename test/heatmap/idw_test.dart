import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/services/idw_service.dart';

HeatmapPoint _at(double x, double y, int rssi) => HeatmapPoint(
      sessionId: 's',
      x: x,
      y: y,
      rssi: rssi,
      ssid: '',
      bssid: '',
      frequency: 0,
      timestamp: DateTime(2026),
    );

double _value(IdwGrid grid, double x, double y) => grid.valueAt(
      ((y - grid.minY) / (grid.maxY - grid.minY) * grid.rows).floor(),
      ((x - grid.minX) / (grid.maxX - grid.minX) * grid.cols).floor(),
    );

void main() {
  const idw = IdwService();

  test('nothing in, nothing out', () {
    expect(idw.compute([]).isEmpty, isTrue);
  });

  test('one reading colors a circle of 3 m and nothing else', () {
    final grid = idw.compute([_at(0, 0, -60)]);
    expect(_value(grid, 0.1, 0.1), closeTo(-60, 1e-9));
    expect(_value(grid, 2.5, 0.1), closeTo(-60, 1e-9));
    expect(_value(grid, 2.6, 2.6), isNaN);
  });

  test('a room nobody entered stays empty', () {
    // A walk around a block of 10 x 10 m.
    final grid = idw.compute([
      for (var i = 0; i <= 10; i++) ...[
        _at(i.toDouble(), 0, -50),
        _at(i.toDouble(), 10, -50),
        _at(0, i.toDouble(), -50),
        _at(10, i.toDouble(), -50),
      ],
    ]);
    expect(_value(grid, 5, 5), isNaN);
    expect(_value(grid, 5, 1), closeTo(-50, 1e-9));
  });

  test('a value between two readings lies between them', () {
    final grid = idw.compute([_at(0, 0, -40), _at(2, 0, -80)]);
    expect(_value(grid, 0.1, 0.1), closeTo(-40, 1));
    expect(_value(grid, 1.1, 0.1), closeTo(-72, 1)); // 1.28 m and 0.79 m away
    expect(_value(grid, 1.9, 0.1), closeTo(-80, 1));
  });

  test('readings on the same spot are averaged', () {
    final grid = idw.compute([_at(0, 0, -40), _at(0, 0, -60)]);
    expect(_value(grid, 0.1, 0.1), closeTo(-50, 1e-9));
  });

  test('a strong reading far away changes nothing', () {
    final alone = idw.compute([_at(0, 0, -80), _at(8, 0, -80)]);
    final strong = idw.compute([_at(0, 0, -80), _at(8, 0, -30)]);
    expect(_value(strong, 0.5, 0.1), _value(alone, 0.5, 0.1));
  });

  test('a huge survey gets larger squares, not more of them', () {
    final grid = idw.compute([_at(0, 0, -50), _at(1000, 10, -50)]);
    expect(grid.cols, 400);
  });
}
