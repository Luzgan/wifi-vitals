import 'package:material_ui/material_ui.dart';
import '../../../../core/utils/metric_scales.dart';
import 'explanation_sheet.dart';
import 'mini_bar_chart.dart';

class LiveMetricCard extends StatelessWidget {
  final String label;

  /// Null when there is nothing to show right now.
  final String? value;
  final String unit;
  final Color color;
  final List<ExplanationItem> Function() buildExplanation;
  final List<double?> history;
  final Color Function(double?) colorForValue;

  const LiveMetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
    required this.colorForValue,
    this.history = const [],
    required this.buildExplanation,
  });

  void _showExplanation(BuildContext context) {
    final items = buildExplanation();
    showExplanationSheet(
      context: context,
      title: label,
      subtitle: value == null ? 'No value right now' : withUnit(value!, unit),
      subtitleColor: color,
      items: items,
    );
  }

  /// The lowest and the highest value, like "12 to 48 ms". Blank as long as
  /// they are the same, which is what the card shows already.
  String _range(double lowest, double highest) {
    final low = lowest.toStringAsFixed(0);
    final high = highest.toStringAsFixed(0);
    if (low == high) return ' ';
    return unit.startsWith('/') ? '$low to $high' : '$low to ${withUnit(high, unit)}';
  }

  @override
  Widget build(BuildContext context) {
    final nonNull = history.whereType<double>().toList();
    final minVal = nonNull.isEmpty ? null : nonNull.reduce((a, b) => a < b ? a : b);
    final maxVal = nonNull.isEmpty ? null : nonNull.reduce((a, b) => a > b ? a : b);

    return GestureDetector(
      onTap: () => _showExplanation(context),
      child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x0F000000)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha:0.04),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Mini bar chart (replaces gradient line)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: MiniBarChart(
              values: history,
              colorForValue: colorForValue,
              height: 24,
            ),
          ),
          // Label with live dot
          Row(
            children: [
              if (value != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF00C853),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: _Shrinking(
                  TextSpan(
                    text: label.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.55),
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.info_outline,
                size: 15,
                color: const Color(0xFF0099FF).withValues(alpha: 0.6),
              ),
            ],
          ),
          const SizedBox(height: 5),
          // Value
          _Shrinking(
            TextSpan(
              children: [
                TextSpan(
                  text: value ?? '--',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: color,
                    letterSpacing: -1,
                    height: 1,
                  ),
                ),
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1A1A2E).withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
          // Min / Max (always reserve space for consistent tile height)
          const SizedBox(height: 4),
          _Shrinking(
            TextSpan(
              text: minVal != null && maxVal != null && nonNull.length > 1
                  ? _range(minVal, maxVal)
                  : ' ', // invisible placeholder to keep height
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF1A1A2E).withValues(alpha: 0.35),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// Text on one line, smaller when it does not fit.
class _Shrinking extends StatelessWidget {
  final InlineSpan text;
  const _Shrinking(this.text);

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(text, maxLines: 1, softWrap: false),
      );
}
