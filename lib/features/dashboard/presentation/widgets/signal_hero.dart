import 'package:material_ui/material_ui.dart';
import '../../../../core/utils/signal_utils.dart';
import '../explanations.dart';
import 'explanation_sheet.dart';
import 'mini_bar_chart.dart';

class SignalHero extends StatelessWidget {
  final int rssi;
  final bool rssiEstimated;
  final int? frequency;
  final List<double?> signalHistory;
  const SignalHero({
    super.key,
    required this.rssi,
    this.rssiEstimated = false,
    this.frequency,
    this.signalHistory = const [],
  });

  void _showExplanation(BuildContext context) {
    final quality = rssiToQuality(rssi);
    showExplanationSheet(
      context: context,
      title: 'Signal strength',
      subtitle: '$rssi dBm, ${qualityLabel(quality).toLowerCase()}',
      subtitleColor: qualityColor(quality),
      items: signalExplanation(rssi,
          estimated: rssiEstimated, frequency: frequency),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quality = rssiToQuality(rssi);
    final color = qualityColor(quality);

    final nonNull = signalHistory.whereType<double>().toList();
    final minRssi = nonNull.isEmpty ? null : nonNull.reduce((a, b) => a < b ? a : b);
    final maxRssi = nonNull.isEmpty ? null : nonNull.reduce((a, b) => a > b ? a : b);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0x0F000000)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha:0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Rings + value
          SizedBox(
            width: 150,
            height: 150,
            child: Stack(
              alignment: Alignment.center,
              children: [
                _Ring(size: 150, color: color, opacity: 0.05, borderOpacity: 0.10),
                _Ring(size: 112, color: color, opacity: 0.07, borderOpacity: 0.16),
                _Ring(size: 74, color: color, opacity: 0.10, borderOpacity: 0.22),
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha:0.06),
                        blurRadius: 12,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(8),
                  // Large text gets as large as the circle allows.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          rssiEstimated ? '~$rssi' : '$rssi',
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF1A1A2E),
                            height: 1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          rssiEstimated ? 'dBm est.' : 'dBm',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1A1A2E).withValues(alpha:0.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            qualityLabel(quality).toUpperCase(),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            qualityDescription(quality),
            style: TextStyle(
              fontSize: 12,
              color: const Color(0xFF1A1A2E).withValues(alpha:0.55),
            ),
          ),
          // Mini bar chart
          if (signalHistory.isNotEmpty) ...[
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: MiniBarChart(
                values: signalHistory,
                colorForValue: (v) =>
                    v == null
                        ? const Color(0xFFBDBDBD)
                        : qualityColor(rssiToQuality(v.toInt())),
                height: 24,
                rangeMin: -100,
                rangeMax: -30,
              ),
            ),
            if (minRssi != null && maxRssi != null && nonNull.length > 1) ...[
              const SizedBox(height: 4),
              Text(
                minRssi == maxRssi
                    ? ' '
                    : '${minRssi.toStringAsFixed(0)} to ${maxRssi.toStringAsFixed(0)} dBm',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.35),
                ),
              ),
            ],
          ],
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => _showExplanation(context),
            child: const Text(
              'What does this mean?',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0099FF),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  final double size;
  final Color color;
  final double opacity;
  final double borderOpacity;

  const _Ring({
    required this.size,
    required this.color,
    required this.opacity,
    required this.borderOpacity,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha:opacity),
        border: Border.all(
          color: color.withValues(alpha:borderOpacity),
          width: 2,
        ),
      ),
    );
  }
}
