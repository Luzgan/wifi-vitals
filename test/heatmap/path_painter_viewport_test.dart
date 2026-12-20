import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/path_painter.dart';

/// Helper: create a minimal HeatmapPoint at the given (x, y).
HeatmapPoint _pt(double x, double y) => HeatmapPoint(
      sessionId: 'test',
      x: x,
      y: y,
      rssi: -50,
      ssid: 'Test',
      bssid: '00:00:00:00:00:00',
      frequency: 5180,
      timestamp: DateTime.now(),
    );

/// Helper: convert world coordinates to canvas using the viewport.
Offset _toCanvas(
    double x, double y, ({double scale, double offsetX, double offsetY}) vp) {
  return Offset(x * vp.scale + vp.offsetX, -y * vp.scale + vp.offsetY);
}

void main() {
  test('the same painter can paint twice', () {
    final painter = PathPainter(points: [_pt(0, 0), _pt(1, 1)]);
    for (var i = 0; i < 2; i++) {
      final recorder = PictureRecorder();
      painter.paint(Canvas(recorder), const Size(400, 800));
      recorder.endRecording().dispose();
    }
  });

  const canvasSize = Size(400, 800); // typical phone portrait

  group('PathPainter.computeViewport', () {
    test('current position maps to canvas center', () {
      final vp = PathPainter.computeViewport(
        size: canvasSize,
        points: [_pt(3, 5), _pt(-2, 1), _pt(0, -3)],
        currentX: 1.0,
        currentY: 2.0,
      );

      final center = _toCanvas(1.0, 2.0, vp);
      expect(center.dx, closeTo(canvasSize.width / 2, 0.01));
      expect(center.dy, closeTo(canvasSize.height / 2, 0.01));
    });

    test('current position at origin maps to canvas center', () {
      final vp = PathPainter.computeViewport(
        size: canvasSize,
        points: [_pt(5, 0), _pt(0, 5)],
        currentX: 0,
        currentY: 0,
      );

      final center = _toCanvas(0, 0, vp);
      expect(center.dx, closeTo(canvasSize.width / 2, 0.01));
      expect(center.dy, closeTo(canvasSize.height / 2, 0.01));
    });

    test('all points within canvas bounds', () {
      final points = [_pt(10, 0), _pt(-5, 3), _pt(2, -8), _pt(0, 12)];
      final vp = PathPainter.computeViewport(
        size: canvasSize,
        points: points,
        currentX: 1.0,
        currentY: 1.0,
      );

      for (final p in points) {
        final c = _toCanvas(p.x, p.y, vp);
        expect(c.dx, greaterThanOrEqualTo(0),
            reason: 'Point (${p.x}, ${p.y}) x=${c.dx} should be >= 0');
        expect(c.dx, lessThanOrEqualTo(canvasSize.width),
            reason:
                'Point (${p.x}, ${p.y}) x=${c.dx} should be <= ${canvasSize.width}');
        expect(c.dy, greaterThanOrEqualTo(0),
            reason: 'Point (${p.x}, ${p.y}) y=${c.dy} should be >= 0');
        expect(c.dy, lessThanOrEqualTo(canvasSize.height),
            reason:
                'Point (${p.x}, ${p.y}) y=${c.dy} should be <= ${canvasSize.height}');
      }
    });

    test('proportional margins grow with distance', () {
      // Small path
      final vpSmall = PathPainter.computeViewport(
        size: canvasSize,
        points: [_pt(5, 0)],
        currentX: 0,
        currentY: 0,
      );

      // Large path
      final vpLarge = PathPainter.computeViewport(
        size: canvasSize,
        points: [_pt(50, 0)],
        currentX: 0,
        currentY: 0,
      );

      // Larger path should have a smaller scale (more zoomed out)
      expect(vpLarge.scale, lessThan(vpSmall.scale));

      // The ratio should not be exactly 10x because margins are proportional
      // With maxDist=5, margin=max(2, 5*0.15)=2, range=7 → scale ∝ 1/7
      // With maxDist=50, margin=max(2, 50*0.15)=7.5, range=57.5 → scale ∝ 1/57.5
      // Ratio ≈ 57.5/7 ≈ 8.2, not exactly 10
      final scaleRatio = vpSmall.scale / vpLarge.scale;
      expect(scaleRatio, greaterThan(7));
      expect(scaleRatio, lessThan(10));
    });

    test('minimum zoom with no points (2m visible range)', () {
      final vp = PathPainter.computeViewport(
        size: canvasSize,
        points: [],
        currentX: 0,
        currentY: 0,
      );

      // maxDist=2.0 (minimum), margin=max(2, 2*0.15)=2, visibleRange=4
      // scale = min(400, 800) / 2 / 4 = 200 / 4 = 50
      expect(vp.scale, closeTo(50, 0.1));

      // Current position at center
      final center = _toCanvas(0, 0, vp);
      expect(center.dx, closeTo(canvasSize.width / 2, 0.01));
      expect(center.dy, closeTo(canvasSize.height / 2, 0.01));
    });

    test('asymmetric path: user at edge of point cloud', () {
      // User at origin, all points far to the northeast
      final points = [_pt(10, 10), _pt(8, 12), _pt(12, 8)];
      final vp = PathPainter.computeViewport(
        size: canvasSize,
        points: points,
        currentX: 0,
        currentY: 0,
      );

      // User should still be centered
      final center = _toCanvas(0, 0, vp);
      expect(center.dx, closeTo(canvasSize.width / 2, 0.01));
      expect(center.dy, closeTo(canvasSize.height / 2, 0.01));

      // All points should be within canvas bounds
      for (final p in points) {
        final c = _toCanvas(p.x, p.y, vp);
        expect(c.dx, greaterThanOrEqualTo(0));
        expect(c.dx, lessThanOrEqualTo(canvasSize.width));
        expect(c.dy, greaterThanOrEqualTo(0));
        expect(c.dy, lessThanOrEqualTo(canvasSize.height));
      }
    });

    test('square canvas produces same scale in both axes', () {
      const squareSize = Size(400, 400);
      final vp = PathPainter.computeViewport(
        size: squareSize,
        points: [_pt(5, 0), _pt(0, 5), _pt(-5, 0), _pt(0, -5)],
        currentX: 0,
        currentY: 0,
      );

      // Scale should be determined by the 5m max distance + margin
      final center = _toCanvas(0, 0, vp);
      expect(center.dx, closeTo(squareSize.width / 2, 0.01));
      expect(center.dy, closeTo(squareSize.height / 2, 0.01));
    });

    test('single point far away is visible', () {
      final vp = PathPainter.computeViewport(
        size: canvasSize,
        points: [_pt(100, 0)],
        currentX: 0,
        currentY: 0,
      );

      final farPoint = _toCanvas(100, 0, vp);
      expect(farPoint.dx, greaterThan(0));
      expect(farPoint.dx, lessThanOrEqualTo(canvasSize.width));
    });
  });
}
