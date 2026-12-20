import 'package:material_ui/material_ui.dart';

class MiniBarChart extends StatelessWidget {
  final List<double?> values;
  final Color Function(double?) colorForValue;
  final double height;
  final double? rangeMin;
  final double? rangeMax;

  const MiniBarChart({
    super.key,
    required this.values,
    required this.colorForValue,
    this.height = 24,
    this.rangeMin,
    this.rangeMax,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(double.infinity, height),
      painter: _MiniBarPainter(
        values: values,
        colorForValue: colorForValue,
        rangeMin: rangeMin,
        rangeMax: rangeMax,
      ),
    );
  }
}

class _MiniBarPainter extends CustomPainter {
  final List<double?> values;
  final Color Function(double?) colorForValue;
  final double? rangeMin;
  final double? rangeMax;

  static const _slotCount = 10;
  static const _barGapRatio = 0.35; // gap is 35% of bar+gap unit

  _MiniBarPainter({
    required this.values,
    required this.colorForValue,
    this.rangeMin,
    this.rangeMax,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final unitWidth = size.width / _slotCount;
    final gap = unitWidth * _barGapRatio;
    final barWidth = unitWidth - gap;
    final minBarHeight = 2.0;

    // Determine range
    final nonNull = values.whereType<double>().toList();
    final lo = rangeMin ?? (nonNull.isEmpty ? 0 : nonNull.reduce((a, b) => a < b ? a : b));
    final hi = rangeMax ?? (nonNull.isEmpty ? 1 : nonNull.reduce((a, b) => a > b ? a : b));
    final span = hi - lo;

    final placeholderPaint = Paint()
      ..color = const Color(0xFF1A1A2E).withValues(alpha: 0.06);

    for (int i = 0; i < _slotCount; i++) {
      final x = i * unitWidth + gap / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 0, barWidth, size.height),
        const Radius.circular(2),
      );

      if (i >= values.length) {
        // Empty placeholder slot
        canvas.drawRRect(rect, placeholderPaint);
        continue;
      }

      final val = values[i];
      if (val == null) {
        canvas.drawRRect(rect, placeholderPaint);
        continue;
      }

      // Normalize height
      final normalized = span > 0 ? ((val - lo) / span).clamp(0.0, 1.0) : 0.5;
      final barHeight = (normalized * (size.height - minBarHeight)) + minBarHeight;
      final barY = size.height - barHeight;

      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, barY, barWidth, barHeight),
        const Radius.circular(2),
      );
      canvas.drawRRect(barRect, Paint()..color = colorForValue(val));
    }
  }

  @override
  bool shouldRepaint(_MiniBarPainter old) =>
      old.values != values || old.rangeMin != rangeMin || old.rangeMax != rangeMax;
}
