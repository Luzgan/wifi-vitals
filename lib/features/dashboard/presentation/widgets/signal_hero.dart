import 'package:material_ui/material_ui.dart';
import '../../../../core/utils/signal_utils.dart';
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
    final rssi = this.rssi;
    final quality = rssiToQuality(rssi);
    final freq = frequency;

    final items = <ExplanationItem>[];

    items.add(richLine([
      plain('Signal strength is measured in dBm. Values closer to 0 are '
          'stronger. Typical WiFi ranges from '),
      highlight('-30'),
      plain(' (very close to router) to '),
      highlight('-90'),
      plain(' (barely connected).'),
    ]));

    items.add(ExplanationGauge(
      value: rssi.toDouble(),
      min: -90,
      max: -30,
      unit: 'dBm',
      zones: const [
        GaugeZone(start: -90, end: -80, color: Color(0xFFD50000), label: 'Very weak'),
        GaugeZone(start: -80, end: -70, color: Color(0xFFFF5252), label: 'Poor'),
        GaugeZone(start: -70, end: -60, color: Color(0xFFFF9100), label: 'Fair'),
        GaugeZone(start: -60, end: -50, color: Color(0xFF64DD17), label: 'Good'),
        GaugeZone(start: -50, end: -30, color: Color(0xFF00C853), label: 'Excellent'),
      ],
    ));

    switch (quality) {
      case SignalQuality.excellent:
        items.add(richLine([
          plain('At '),
          highlight('$rssi dBm'),
          plain(', your signal is excellent. You\'re very close '
              'to your router and should get the best possible speeds.'),
        ]));
      case SignalQuality.good:
        items.add(richLine([
          plain('At '),
          highlight('$rssi dBm'),
          plain(', your signal is good. Streaming, video calls, and browsing will all be smooth.'),
        ]));
      case SignalQuality.fair:
        items.add(richLine([
          plain('At '),
          highlight('$rssi dBm'),
          plain(', your signal is fair. Basic browsing and streaming should work, '
              'but you might notice occasional slowdowns.'),
        ]));
      case SignalQuality.poor:
        items.add(richLine([
          plain('At '),
          highlight('$rssi dBm'),
          plain(', your signal is weak. You may experience frequent drops and choppy video calls. '
              'Try moving closer to your router.'),
        ]));
      case SignalQuality.veryWeak:
        items.add(richLine([
          plain('At '),
          highlight('$rssi dBm'),
          plain(', you\'re barely connected. Move much closer to your router.'),
        ]));
    }

    if (freq != null && freq > 0) {
      final band = frequencyToBand(freq);
      if (band == '5 GHz' || band == '6 GHz') {
        items.add(richLine([
          plain('You\'re on the '),
          highlight(band),
          plain(' band, which is faster but has shorter range. '
              'If signal is weak, switching to 2.4 GHz gives better range.'),
        ]));
      } else if (band == '2.4 GHz') {
        items.add(richLine([
          plain('You\'re on the '),
          highlight('2.4 GHz'),
          plain(' band, which has better range but lower top speed. '
              'If you\'re close to the router, switching to 5 GHz could give faster speeds.'),
        ]));
      }
    }

    showExplanationSheet(
      context: context,
      title: 'Signal Strength',
      subtitle: '$rssi dBm — ${qualityLabel(quality)}',
      subtitleColor: qualityColor(quality),
      items: items,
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
                '${minRssi.toStringAsFixed(0)} — ${maxRssi.toStringAsFixed(0)} dBm',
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
