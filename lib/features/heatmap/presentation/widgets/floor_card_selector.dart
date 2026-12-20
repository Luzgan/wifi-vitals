import 'package:material_ui/material_ui.dart';
import '../../../../core/utils/signal_utils.dart';

class FloorStats {
  final int pointCount;
  final int avgRssi;
  final int minRssi;
  final int maxRssi;

  const FloorStats({
    required this.pointCount,
    required this.avgRssi,
    required this.minRssi,
    required this.maxRssi,
  });
}

class FloorCardSelector extends StatelessWidget {
  final List<int> floors;
  final int selectedFloor;
  final Map<int, FloorStats> floorStats;
  final ValueChanged<int> onFloorSelected;

  const FloorCardSelector({
    super.key,
    required this.floors,
    required this.selectedFloor,
    required this.floorStats,
    required this.onFloorSelected,
  });

  static const _expandedHeight = 54.0;
  static const _collapsedHeight = 28.0;
  static const _gap = 4.0;
  static const _duration = Duration(milliseconds: 250);
  static const _curve = Curves.easeInOut;

  double get _totalHeight {
    final n = floors.length;
    return _expandedHeight + (_collapsedHeight + _gap) * (n - 1);
  }

  /// Highest floor first (top of screen = top of building).
  List<int> get _visualOrder {
    return List<int>.from(floors)..sort((a, b) => b.compareTo(a));
  }

  double _topForIndex(int visualIndex) {
    final ordered = _visualOrder;
    final selectedVisualIdx = ordered.indexOf(selectedFloor);
    double top = 0;
    for (int i = 0; i < visualIndex; i++) {
      top += (i == selectedVisualIdx ? _expandedHeight : _collapsedHeight) +
          _gap;
    }
    return top;
  }

  @override
  Widget build(BuildContext context) {
    final ordered = _visualOrder;
    final selectedIdx = ordered.indexOf(selectedFloor);

    // Paint non-selected cards first, selected card last (z-order on top).
    final children = <Widget>[];
    for (int i = 0; i < ordered.length; i++) {
      if (i == selectedIdx) continue;
      children.add(_buildCard(ordered[i], i, false));
    }
    children.add(_buildCard(ordered[selectedIdx], selectedIdx, true));

    return SizedBox(
      height: _totalHeight,
      child: Stack(children: children),
    );
  }

  Widget _buildCard(int floor, int visualIndex, bool isSelected) {
    final stats = floorStats[floor];
    final top = _topForIndex(visualIndex);

    return AnimatedPositioned(
      duration: _duration,
      curve: _curve,
      top: top,
      left: 0,
      right: 0,
      height: isSelected ? _expandedHeight : _collapsedHeight,
      child: GestureDetector(
        onTap: isSelected ? null : () => onFloorSelected(floor),
        child: AnimatedContainer(
          duration: _duration,
          curve: _curve,
          clipBehavior: Clip.antiAlias,
          // ignore: deprecated_member_use
          transform: Matrix4.identity()..scale(isSelected ? 1.0 : 0.97),
          transformAlignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF0099FF)
                : const Color(0xFFF5F5F7),
            borderRadius: BorderRadius.circular(isSelected ? 12 : 10),
            border: isSelected
                ? null
                : Border.all(
                    color:
                        const Color(0xFF1A1A2E).withValues(alpha: 0.06)),
            boxShadow: [
              if (isSelected)
                BoxShadow(
                  color: const Color(0xFF0099FF).withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                )
              else
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
            ],
          ),
          padding:
              EdgeInsets.symmetric(horizontal: 14, vertical: isSelected ? 8 : 0),
          child: isSelected
              ? _ExpandedContent(floor: floor, stats: stats)
              : _CollapsedContent(floor: floor, stats: stats),
        ),
      ),
    );
  }
}

class _ExpandedContent extends StatelessWidget {
  final int floor;
  final FloorStats? stats;

  const _ExpandedContent({required this.floor, this.stats});

  @override
  Widget build(BuildContext context) {
    final quality = stats != null
        ? rssiToQuality(stats!.avgRssi)
        : SignalQuality.veryWeak;
    final qColor = qualityColor(quality);
    final qLabel = qualityLabel(quality);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Row 1: floor name + quality badge
        Row(
          children: [
            Text(
              'Floor $floor',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const Spacer(),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: qColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              qLabel,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // Row 2: mini stats
        if (stats != null)
          Text(
            '${stats!.avgRssi} dBm avg \u2022 ${stats!.pointCount} pts',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
      ],
    );
  }
}

class _CollapsedContent extends StatelessWidget {
  final int floor;
  final FloorStats? stats;

  const _CollapsedContent({required this.floor, this.stats});

  @override
  Widget build(BuildContext context) {
    final qColor = stats != null
        ? qualityColor(rssiToQuality(stats!.avgRssi))
        : const Color(0xFFBDBDBD);

    return Row(
      children: [
        Text(
          'Floor $floor',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
          ),
        ),
        const Spacer(),
        if (stats != null)
          Text(
            '${stats!.avgRssi} dBm',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: qColor.withValues(alpha: 0.7),
            ),
          ),
      ],
    );
  }
}
