import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../../../core/utils/metric_scales.dart';

// ── Content model ──

sealed class ExplanationItem {}

class ExplanationText extends ExplanationItem {
  final List<InlineSpan> spans;
  ExplanationText(this.spans);
}

class ExplanationGauge extends ExplanationItem {
  final double value;
  final MetricScale scale;
  ExplanationGauge(this.value, this.scale);
}

// ── Helpers for building rich text ──

const _plainStyle = TextStyle(
  fontSize: 13,
  height: 1.5,
  color: Color(0xB31A1A2E), // 0.7 alpha
);

const _highlightStyle = TextStyle(
  fontSize: 13,
  height: 1.5,
  fontWeight: FontWeight.w700,
  color: Color(0xFF0099FF),
);

InlineSpan plain(String text) => TextSpan(text: text, style: _plainStyle);
InlineSpan highlight(String text) => TextSpan(text: text, style: _highlightStyle);

ExplanationText richLine(List<InlineSpan> spans) => ExplanationText(spans);

// ── Sheet ──

void showExplanationSheet({
  required BuildContext context,
  required String title,
  required String subtitle,
  required Color subtitleColor,
  required List<ExplanationItem> items,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    backgroundColor: Colors.white,
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.50,
      minChildSize: 0.25,
      maxChildSize: 0.85,
      expand: false,
      builder: (context, scrollController) => SingleChildScrollView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1A1A2E),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: subtitleColor,
              ),
            ),
            const SizedBox(height: 16),
            for (final item in items) ...[
              switch (item) {
                ExplanationText(:final spans) =>
                  Text.rich(TextSpan(children: spans)),
                ExplanationGauge() => _GaugeWidget(gauge: item),
              },
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    ),
  );
}

// ── Gauge widget ──

class _GaugeWidget extends StatelessWidget {
  final ExplanationGauge gauge;
  const _GaugeWidget({required this.gauge});

  /// One size for all labels: as large as the longest one allows.
  double _labelScale(TextStyle style, double width, double wanted) {
    var scale = wanted;
    for (final zone in gauge.scale.zones) {
      final label = TextPainter(
        text: TextSpan(text: zone.label, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      scale = math.min(scale, width / label.width);
      label.dispose();
    }
    return scale;
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final labelStyle = style.copyWith(
      fontSize: 9,
      fontWeight: FontWeight.w600,
      color: const Color(0xFF1A1A2E).withValues(alpha: 0.4),
    );
    final zones = gauge.scale.zones;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Zone labels above track
          LayoutBuilder(
            builder: (context, space) {
              final scale = _labelScale(
                labelStyle,
                space.maxWidth / zones.length - 6,
                MediaQuery.textScalerOf(context).scale(9) / 9,
              );
              return Row(
                children: [
                  for (final zone in zones)
                    Expanded(
                      child: Text(
                        zone.label,
                        maxLines: 1,
                        softWrap: false,
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.linear(scale),
                        style: labelStyle,
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 2),
          // Gauge track + marker
          SizedBox(
            height: 28,
            child: CustomPaint(
              size: const Size(double.infinity, 28),
              painter: _GaugePainter(gauge: gauge, style: style),
            ),
          ),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final ExplanationGauge gauge;
  final TextStyle style;
  _GaugePainter({required this.gauge, required this.style});

  @override
  void paint(Canvas canvas, Size size) {
    final trackHeight = 10.0;
    final trackY = 0.0;
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, trackY, size.width, trackHeight),
      const Radius.circular(5),
    );

    // Clip to rounded track
    canvas.save();
    canvas.clipRRect(trackRect);

    final zones = gauge.scale.zones;
    final zoneWidth = size.width / zones.length;
    for (final (i, zone) in zones.indexed) {
      canvas.drawRect(
        Rect.fromLTWH(i * zoneWidth, trackY, zoneWidth, trackHeight),
        Paint()..color = zone.color.withValues(alpha: 0.5),
      );
    }
    canvas.restore();

    // Track border
    canvas.drawRRect(
      trackRect,
      Paint()
        ..color = const Color(0xFF1A1A2E).withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5,
    );

    // Marker
    final markerX = gauge.scale.positionOf(gauge.value) * size.width;
    final markerTop = trackY + trackHeight + 2;
    final markerColor = gauge.scale.colorOf(gauge.value);

    // Triangle pointing up
    final path = Path()
      ..moveTo(markerX, markerTop)
      ..lineTo(markerX - 4, markerTop + 6)
      ..lineTo(markerX + 4, markerTop + 6)
      ..close();
    canvas.drawPath(path, Paint()..color = markerColor);

    // Value label
    final value = gauge.value;
    final digits = value == value.roundToDouble() ? 0 : 1;
    final tp = TextPainter(
      text: TextSpan(
        text: withUnit(value.toStringAsFixed(digits), gauge.scale.unit),
        style: style.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: markerColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    // Clamp label so it doesn't overflow the track edges
    final labelX = (markerX - tp.width / 2).clamp(0.0, size.width - tp.width);
    tp.paint(canvas, Offset(labelX, markerTop + 7));
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.gauge.value != gauge.value;
}
