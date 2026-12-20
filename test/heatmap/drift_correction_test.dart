import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/services/drift_correction_service.dart';

HeatmapPoint _at(double x, double y) => HeatmapPoint(
      sessionId: 's',
      x: x,
      y: y,
      rssi: -50,
      ssid: '',
      bssid: '',
      frequency: 0,
      timestamp: DateTime(2026),
    );

void main() {
  group('closing the path', () {
    test('the start stays, the end lands on the start', () {
      final points = [_at(0, 0), _at(4, 0), _at(4, 4), _at(1, 1)];
      final closed =
          DriftCorrectionService.applyLoopClosure(points, endX: 1, endY: 1);
      expect(closed.first.x, 0);
      expect(closed.first.y, 0);
      expect(closed.last.x, closeTo(0, 1e-9));
      expect(closed.last.y, closeTo(0, 1e-9));
    });

    test('a point halfway along the walk moves by half the gap', () {
      final points = [_at(0, 0), _at(5, 0), _at(10, 0)];
      final closed =
          DriftCorrectionService.applyLoopClosure(points, endX: 10, endY: 0);
      expect(closed[1].x, closeTo(0, 1e-9)); // 5 - 10 * 0.5
    });

    test('readings taken while standing still stay together', () {
      final points = [
        _at(0, 0),
        for (var i = 0; i < 20; i++) _at(3, 0),
        _at(6, 0),
      ];
      final closed =
          DriftCorrectionService.applyLoopClosure(points, endX: 6, endY: 0);
      expect(closed.sublist(1, 21).map((p) => p.x).toSet(), hasLength(1));
    });

    test('steps after the last reading count too', () {
      final closed = DriftCorrectionService.applyLoopClosure([_at(5, 0)],
          endX: 10, endY: 0);
      expect(closed.single.x, closeTo(0, 1e-9));
    });

    test('a survey on one spot does not move', () {
      final closed = DriftCorrectionService.applyLoopClosure(
          [_at(0, 0), _at(0, 0)],
          endX: 0, endY: 0);
      expect(closed.map((p) => p.x), everyElement(0));
    });
  });

  group('asking about the start', () {
    test('up to 2.5 m on short walks', () {
      expect(DriftCorrectionService.isNearStart(2.4, 0, walked: 20), isTrue);
      expect(DriftCorrectionService.isNearStart(2.6, 0, walked: 20), isFalse);
    });

    test('not when there is nothing to correct', () {
      expect(DriftCorrectionService.canClose(0, 0, walked: 20), isFalse);
      expect(DriftCorrectionService.canClose(1, 1, walked: 20), isTrue);
      expect(DriftCorrectionService.canClose(9, 1, walked: 20), isFalse);
    });

    test('up to 5% of the distance on long ones', () {
      expect(DriftCorrectionService.isNearStart(4.9, 0, walked: 100), isTrue);
      expect(DriftCorrectionService.isNearStart(5.1, 0, walked: 100), isFalse);
    });
  });
}
