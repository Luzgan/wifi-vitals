import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../data/services/drift_correction_service.dart';
import '../providers/heatmap_providers.dart';
import 'widgets/path_painter.dart';
import 'widgets/signal_color.dart';

class RecordingScreen extends ConsumerStatefulWidget {
  const RecordingScreen({super.key});

  @override
  ConsumerState<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends ConsumerState<RecordingScreen>
    with WidgetsBindingObserver {
  /// The hint on how to walk is shown for this many steps.
  static const _hintSteps = 5;

  /// True while the survey is being closed, so a second tap does nothing.
  bool _closing = false;

  HeatmapRecordingNotifier get _notifier =>
      ref.read(heatmapRecordingProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Start recording when screen opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifier.startRecording();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android gives no sensor readings to a hidden app, so steps would be
    // missing. The survey waits until the user taps Resume.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _notifier.pauseRecording();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onLeave();
      },
      child: _buildScreen(context),
    );
  }

  Widget _buildScreen(BuildContext context) {
    final state = ref.watch(heatmapRecordingProvider);
    final isRecording = state.phase == RecordingPhase.recording;
    final isPaused = state.phase == RecordingPhase.paused;

    // Distance to start indicator
    final distToStart =
        DriftCorrectionService.distanceToStart(state.x, state.y);
    final nearStart = DriftCorrectionService.isNearStart(
      state.x,
      state.y,
      walked: state.distanceWalked,
    );
    final lastReading = state.points.lastOrNull;
    final hint = isPaused
        ? 'Paused. Go on from this spot.'
        : state.stepCount < _hintSteps
            ? 'Hold the phone flat, pointing where you walk. Walk slowly.'
            : null;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      body: SafeArea(
        child: Column(
          children: [
            // ── Top stats bar ──
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      // Close button
                      GestureDetector(
                        onTap: _onLeave,
                        behavior: HitTestBehavior.opaque,
                        child: const Padding(
                          padding: EdgeInsets.fromLTRB(12, 12, 12, 12),
                          child: Icon(Icons.close_rounded,
                              color: Color(0xFF1A1A2E)),
                        ),
                      ),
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
                      const SizedBox(width: 12),
                    ],
                  ),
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
                        value: lastReading == null
                            ? '--'
                            : lastReading.connected
                                ? '${lastReading.rssi} dBm'
                                : 'No WiFi',
                        valueColor: lastReading == null
                            ? null
                            : pointColor(lastReading),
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
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: PathPainter(
                          points: state.points,
                          currentX: state.x,
                          currentY: state.y,
                          headingDeg: state.headingDeg,
                          showCurrentPosition: isRecording || isPaused,
                          accuracyRadius: state.accuracyRadius,
                        ),
                      ),
                      if (hint != null)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: _Hint(hint),
                        ),
                    ],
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
                      'Counts your steps. Without it the app cannot tell '
                          'that you move, so every reading lands on the same '
                          'spot.',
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
                      state.hasCompass
                          ? 'Follows your turns. Without it the direction '
                              'comes from the compass alone, which is less '
                              'steady, so the path may zigzag.'
                          : 'Follows your turns. This phone has neither a '
                              'gyroscope nor a compass, so the app cannot '
                              'tell which way you walk and the map will be '
                              'wrong.',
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
                      state.hasGyroscope
                          ? 'Shows where north is. Without it the direction '
                              'comes from the gyroscope alone. Up on the map '
                              'is the way you faced at the start, and the '
                              'path slowly turns on long walks.'
                          : 'Shows where north is. This phone has neither a '
                              'compass nor a gyroscope, so the app cannot '
                              'tell which way you walk and the map will be '
                              'wrong.',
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
                        'Notices when you change floors. Without it every '
                            'reading is stored on one floor.',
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
                        color: _accuracyColor(state.accuracyRadius)),
                    const SizedBox(width: 4),
                    Text(
                      '±${state.accuracyRadius.toStringAsFixed(1)}m',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _accuracyColor(state.accuracyRadius),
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
                          _notifier.pauseRecording();
                        } else if (isPaused) {
                          _notifier.resumeRecording();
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
                      onTap: _onSave,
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

  /// The back button, the back gesture and the cross.
  Future<void> _onLeave() async {
    if (_closing) return;
    if (ref.read(heatmapRecordingProvider).points.isEmpty) {
      return _onDiscard();
    }
    final choice = await showDialog<_LeaveChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave this survey?'),
        content: const Text('Save the readings so far, or delete them.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _LeaveChoice.discard),
            child: const Text('Delete',
                style: TextStyle(color: Color(0xFFFF5252))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep recording'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _LeaveChoice.save),
            child: const Text('Save',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _LeaveChoice.save:
        await _onSave();
      case _LeaveChoice.discard:
        await _onDiscard();
      case null:
        break;
    }
  }

  Future<void> _onDiscard() async {
    if (_closing) return;
    _closing = true;
    await _notifier.discard();
    _leave();
  }

  Future<void> _onSave() async {
    if (_closing) return;
    _closing = true;
    final result = await _notifier.stopRecording();

    if (result.canLoopClose && mounted) {
      final backAtStart = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Are you back where you started?'),
          content: Text(
            'On the map you are '
            '${result.distanceToStart.toStringAsFixed(1)} m away from the '
            'start. If you really stand on the same spot, the path can be '
            'shifted so that both ends meet.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No, leave it'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Yes, same spot',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
      if (backAtStart == true) {
        await _notifier.applyLoopClosure();
        return _leave();
      }
    }
    await _notifier.finalize();
    _leave();
  }

  void _leave() {
    if (!mounted) return;
    ref.read(heatmapSessionsProvider.notifier).load();
    Navigator.of(context).pop();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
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
  Color _accuracyColor(double radius) {
    if (radius < 2) return const Color(0xFF00C853);
    if (radius < 5) return const Color(0xFFFF9100);
    return const Color(0xFFFF5252);
  }
}

enum _LeaveChoice { save, discard }

/// A short instruction at the bottom of the map.
class _Hint extends StatelessWidget {
  final String text;
  const _Hint(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE5F5FF),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Color(0xFF1A1A2E),
          height: 1.4,
        ),
      ),
    );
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
