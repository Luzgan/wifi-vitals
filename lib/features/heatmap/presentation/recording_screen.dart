import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../data/services/drift_correction_service.dart';
import '../providers/heatmap_providers.dart';
import 'widgets/path_painter.dart';

class RecordingScreen extends ConsumerStatefulWidget {
  const RecordingScreen({super.key});

  @override
  ConsumerState<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends ConsumerState<RecordingScreen> {
  @override
  void initState() {
    super.initState();
    // Start recording when screen opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(heatmapRecordingProvider.notifier).startRecording();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(heatmapRecordingProvider);
    final isRecording = state.phase == RecordingPhase.recording;
    final isPaused = state.phase == RecordingPhase.paused;

    // Distance to start indicator
    final distToStart =
        DriftCorrectionService.distanceToStart(state.x, state.y);
    final nearStart = DriftCorrectionService.isNearStart(state.x, state.y);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      body: SafeArea(
        child: Column(
          children: [
            // ── Top stats bar ──
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      // Back button
                      GestureDetector(
                        onTap: () => _onStop(context),
                        child: const Icon(Icons.close_rounded,
                            color: Color(0xFF1A1A2E)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          state.session?.name ?? 'Recording',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1A1A2E),
                          ),
                        ),
                      ),
                      // Recording indicator
                      if (isRecording)
                        Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFF5252),
                            shape: BoxShape.circle,
                          ),
                        ),
                      if (isPaused)
                        const Icon(Icons.pause_rounded,
                            size: 16, color: Color(0xFFFF9100)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Stats row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _StatChip(
                        label: 'Steps',
                        value: '${state.stepCount}',
                      ),
                      _StatChip(
                        label: 'Points',
                        value: '${state.points.length}',
                      ),
                      _StatChip(
                        label: 'Time',
                        value: _formatDuration(state.elapsed),
                      ),
                      _StatChip(
                        label: 'RSSI',
                        value: state.currentRssi != null
                            ? '${state.currentRssiEstimated ? "~" : ""}${state.currentRssi} dBm'
                            : '--',
                        valueColor: state.currentRssi != null
                            ? _rssiColor(state.currentRssi!)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // ── Canvas ──
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF1A1A2E).withValues(alpha: 0.06),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: CustomPaint(
                    painter: PathPainter(
                      points: state.points,
                      currentX: state.x,
                      currentY: state.y,
                      headingDeg: state.headingDeg,
                      showCurrentPosition: isRecording || isPaused,
                      confidenceRadius: state.confidenceRadius,
                    ),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),

            // ── Sensor status indicators ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _SensorChip(
                    label: 'Accel',
                    available: state.hasAccelerometer,
                    onTap: () => _showSensorInfo(
                      context,
                      'Accelerometer',
                      state.hasAccelerometer,
                      'Detects your steps as you walk. '
                          'Essential for position tracking — without it, '
                          'the heatmap cannot record your movement.',
                    ),
                  ),
                  const SizedBox(width: 8),
                  _SensorChip(
                    label: 'Gyro',
                    available: state.hasGyroscope,
                    onTap: () => _showSensorInfo(
                      context,
                      'Gyroscope',
                      state.hasGyroscope,
                      'Provides smooth, responsive heading changes. '
                          'Without it, heading relies on the compass alone, '
                          'which is noisier and may cause zigzag paths.',
                    ),
                  ),
                  const SizedBox(width: 8),
                  _SensorChip(
                    label: 'Compass',
                    available: state.hasCompass,
                    onTap: () => _showSensorInfo(
                      context,
                      'Compass',
                      state.hasCompass,
                      'Provides absolute heading direction (north reference). '
                          'Without it, heading comes from the gyroscope only '
                          'and may drift over time.',
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (PlatformCapabilities.enableMultiFloor)
                    _SensorChip(
                      label: 'Baro',
                      available: state.hasBarometer,
                      onTap: () => _showSensorInfo(
                        context,
                        'Barometer',
                        state.hasBarometer,
                        'Detects floor changes via air pressure. '
                            'Without it, all measurements are recorded '
                            'on floor 0 — multi-floor mapping is unavailable.',
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // ── Compass + floor + distance to start ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.explore_rounded,
                      size: 16,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.4)),
                  const SizedBox(width: 4),
                  Text(
                    '${state.headingDeg.toStringAsFixed(0)}°',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
                    ),
                  ),
                  if (PlatformCapabilities.enableMultiFloor) ...[
                    const SizedBox(width: 16),
                    Icon(Icons.layers_rounded,
                        size: 16,
                        color: state.hasBarometer
                            ? const Color(0xFF1A1A2E).withValues(alpha: 0.4)
                            : const Color(0xFFFF5252).withValues(alpha: 0.5)),
                    const SizedBox(width: 4),
                    Text(
                      state.hasBarometer
                          ? 'Floor ${state.floor}'
                          : 'Floor N/A',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: state.hasBarometer
                            ? const Color(0xFF1A1A2E).withValues(alpha: 0.5)
                            : const Color(0xFFFF5252).withValues(alpha: 0.5),
                      ),
                    ),
                  ],
                  if (state.points.isNotEmpty) ...[
                    const SizedBox(width: 16),
                    Icon(
                      nearStart
                          ? Icons.my_location_rounded
                          : Icons.near_me_rounded,
                      size: 16,
                      color: nearStart
                          ? const Color(0xFF00C853)
                          : const Color(0xFF1A1A2E).withValues(alpha: 0.4),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${distToStart.toStringAsFixed(1)}m',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: nearStart
                            ? const Color(0xFF00C853)
                            : const Color(0xFF1A1A2E).withValues(alpha: 0.5),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Icon(Icons.gps_fixed_rounded,
                        size: 16,
                        color: _confidenceColor(state.confidenceRadius)),
                    const SizedBox(width: 4),
                    Text(
                      '±${state.confidenceRadius.toStringAsFixed(1)}m',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _confidenceColor(state.confidenceRadius),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ── Controls ──
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Row(
                children: [
                  // Pause / Resume
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        if (isRecording) {
                          ref
                              .read(heatmapRecordingProvider.notifier)
                              .pauseRecording();
                        } else if (isPaused) {
                          ref
                              .read(heatmapRecordingProvider.notifier)
                              .resumeRecording();
                        }
                      },
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF0099FF)
                                .withValues(alpha: 0.3),
                          ),
                        ),
                        child: Center(
                          child: Text(
                            isRecording ? 'Pause' : 'Resume',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0099FF),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Stop
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _onStop(context),
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0099FF), Color(0xFF7C4DFF)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Center(
                          child: Text(
                            'Stop & Save',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onStop(BuildContext context) async {
    final notifier = ref.read(heatmapRecordingProvider.notifier);
    final result = notifier.stopRecording();

    if (result.canLoopClose && context.mounted) {
      final apply = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Loop Closure'),
          content: Text(
            'You ended ${result.distanceToStart.toStringAsFixed(1)}m '
            'from your starting point.\n\n'
            'Apply drift correction? This straightens the path by '
            'distributing the position error evenly across all points.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Skip'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );

      if (apply == true) {
        await notifier.applyLoopClosure();
      } else {
        notifier.finalize();
      }
    } else {
      notifier.finalize();
    }

    // Refresh session list
    ref.read(heatmapSessionsProvider.notifier).load();

    if (context.mounted) Navigator.of(context).pop();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Color _rssiColor(int rssi) {
    if (rssi >= -50) return const Color(0xFF00C853);
    if (rssi >= -65) return const Color(0xFFFF9100);
    return const Color(0xFFFF5252);
  }

  void _showSensorInfo(
    BuildContext context,
    String name,
    bool available,
    String description,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              available ? Icons.check_circle_rounded : Icons.cancel_rounded,
              color: available
                  ? const Color(0xFF00C853)
                  : const Color(0xFFFF5252),
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              name,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: Text(
          available
              ? 'Sensor is working normally.'
              : description,
          style: const TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Green < 2m, orange 2-5m, red > 5m.
  Color _confidenceColor(double radius) {
    if (radius < 2) return const Color(0xFF00C853);
    if (radius < 5) return const Color(0xFFFF9100);
    return const Color(0xFFFF5252);
  }
}

class _SensorChip extends StatelessWidget {
  final String label;
  final bool available;
  final VoidCallback onTap;

  const _SensorChip({
    required this.label,
    required this.available,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: available
              ? const Color(0xFF00C853).withValues(alpha: 0.08)
              : const Color(0xFFFF5252).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              available ? Icons.check_rounded : Icons.close_rounded,
              size: 12,
              color: available
                  ? const Color(0xFF00C853)
                  : const Color(0xFFFF5252),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: available
                    ? const Color(0xFF00C853)
                    : const Color(0xFFFF5252),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _StatChip({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: valueColor ?? const Color(0xFF1A1A2E),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF1A1A2E).withValues(alpha: 0.4),
          ),
        ),
      ],
    );
  }
}
