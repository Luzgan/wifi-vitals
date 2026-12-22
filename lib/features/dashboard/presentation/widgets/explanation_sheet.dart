import 'package:material_ui/material_ui.dart';

// ── Content model ──

sealed class ExplanationItem {}

class ExplanationText extends ExplanationItem {
  final List<InlineSpan> spans;
  ExplanationText(this.spans);
}

class ExplanationGauge extends ExplanationItem {
  final double value;
  final double min;
  final double max;
  final String unit;
  final List<GaugeZone> zones;

  ExplanationGauge({
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.zones,
  });
}

class GaugeZone {
  final double start;
  final double end;
  final Color color;
  final String label;

  const GaugeZone({
    required this.start,
    required this.end,
    required this.color,
    required this.label,
  });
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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Zone labels above track
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(9) * 1.55,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final totalWidth = constraints.maxWidth;
                final span = gauge.max - gauge.min;
                if (span <= 0) return const SizedBox.shrink();

                return Stack(
                  children: [
                    for (final zone in gauge.zones)
                      Positioned(
                        left: ((zone.start - gauge.min) / span) * totalWidth,
                        width: ((zone.end - zone.start) / span) * totalWidth,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            zone.label,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1A1A2E)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 2),
          // Gauge track + marker
          SizedBox(
            height: 28,
            child: CustomPaint(
              size: const Size(double.infinity, 28),
              painter: _GaugePainter(gauge: gauge),
            ),
          ),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final ExplanationGauge gauge;
  _GaugePainter({required this.gauge});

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

    final span = gauge.max - gauge.min;
    if (span > 0) {
      for (final zone in gauge.zones) {
        final x1 = ((zone.start - gauge.min) / span) * size.width;
        final x2 = ((zone.end - gauge.min) / span) * size.width;
        canvas.drawRect(
          Rect.fromLTWH(x1, trackY, x2 - x1, trackHeight),
          Paint()..color = zone.color.withValues(alpha: 0.5),
        );
      }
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
    if (span > 0) {
      final normalized = ((gauge.value - gauge.min) / span).clamp(0.0, 1.0);
      final markerX = normalized * size.width;
      final markerTop = trackY + trackHeight + 2;

      // Triangle pointing up
      final path = Path()
        ..moveTo(markerX, markerTop)
        ..lineTo(markerX - 4, markerTop + 6)
        ..lineTo(markerX + 4, markerTop + 6)
        ..close();

      // Find zone color for current value
      var markerColor = const Color(0xFF0099FF);
      for (final zone in gauge.zones) {
        if (gauge.value >= zone.start && gauge.value <= zone.end) {
          markerColor = zone.color;
          break;
        }
      }

      canvas.drawPath(path, Paint()..color = markerColor);

      // Value label
      final label = '${gauge.value.toStringAsFixed(gauge.value == gauge.value.roundToDouble() ? 0 : 1)} ${gauge.unit}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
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
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.gauge.value != gauge.value;
}
