import 'dart:async';
import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/models/ping_result.dart';
import '../../../data/services/wifi_info_service.dart';
import '../../../data/services/ping_service.dart';
import '../data/heatmap_database.dart';
import '../data/models/heatmap_point.dart';
import '../data/models/heatmap_session.dart';
import '../data/services/drift_correction_service.dart';
import '../data/services/floor_detection_service.dart';
import '../data/services/position_tracking_service.dart';
import '../presentation/step_calibration_sheet.dart';

// ── Singletons ──

final heatmapDatabaseProvider = Provider((ref) => HeatmapDatabase());

// ── Session list ──

final heatmapSessionsProvider =
    StateNotifierProvider<HeatmapSessionsNotifier, List<HeatmapSession>>(
        (ref) {
  return HeatmapSessionsNotifier(ref.watch(heatmapDatabaseProvider));
});

class HeatmapSessionsNotifier extends StateNotifier<List<HeatmapSession>> {
  final HeatmapDatabase _db;

  HeatmapSessionsNotifier(this._db) : super([]) {
    load();
  }

  Future<void> load() async {
    state = await _db.getSessions();
  }

  Future<void> deleteSession(String id) async {
    await _db.deleteSession(id);
    state = state.where((s) => s.id != id).toList();
  }
}

// ── Recording state ──

enum RecordingPhase { idle, recording, paused }

class RecordingState {
  final RecordingPhase phase;
  final HeatmapSession? session;
  final List<HeatmapPoint> points;
  final double x;
  final double y;
  final int floor;
  final int stepCount;
  final double headingDeg;
  final Duration elapsed;
  final int? currentRssi;
  final bool currentRssiEstimated;

  /// Estimated position confidence radius in meters.
  /// Grows with distance walked, shrinks on revisit corrections.
  final double confidenceRadius;

  // Sensor availability
  final bool hasAccelerometer;
  final bool hasGyroscope;
  final bool hasCompass;
  final bool hasBarometer;

  const RecordingState({
    this.phase = RecordingPhase.idle,
    this.session,
    this.points = const [],
    this.x = 0,
    this.y = 0,
    this.floor = 0,
    this.stepCount = 0,
    this.headingDeg = 0,
    this.elapsed = Duration.zero,
    this.currentRssi,
    this.currentRssiEstimated = false,
    this.confidenceRadius = 0.5,
    this.hasAccelerometer = true,
    this.hasGyroscope = true,
    this.hasCompass = true,
    this.hasBarometer = true,
  });

  RecordingState copyWith({
    RecordingPhase? phase,
    HeatmapSession? session,
    List<HeatmapPoint>? points,
    double? x,
    double? y,
    int? floor,
    int? stepCount,
    double? headingDeg,
    Duration? elapsed,
    int? currentRssi,
    bool? currentRssiEstimated,
    double? confidenceRadius,
    bool? hasAccelerometer,
    bool? hasGyroscope,
    bool? hasCompass,
    bool? hasBarometer,
  }) {
    return RecordingState(
      phase: phase ?? this.phase,
      session: session ?? this.session,
      points: points ?? this.points,
      x: x ?? this.x,
      y: y ?? this.y,
      floor: floor ?? this.floor,
      stepCount: stepCount ?? this.stepCount,
      headingDeg: headingDeg ?? this.headingDeg,
      elapsed: elapsed ?? this.elapsed,
      currentRssi: currentRssi ?? this.currentRssi,
      currentRssiEstimated: currentRssiEstimated ?? this.currentRssiEstimated,
      confidenceRadius: confidenceRadius ?? this.confidenceRadius,
      hasAccelerometer: hasAccelerometer ?? this.hasAccelerometer,
      hasGyroscope: hasGyroscope ?? this.hasGyroscope,
      hasCompass: hasCompass ?? this.hasCompass,
      hasBarometer: hasBarometer ?? this.hasBarometer,
    );
  }
}

final heatmapRecordingProvider =
    StateNotifierProvider<HeatmapRecordingNotifier, RecordingState>((ref) {
  return HeatmapRecordingNotifier(
    db: ref.watch(heatmapDatabaseProvider),
    wifiService: WifiInfoService(),
    pingService: PingService(),
  );
});

class HeatmapRecordingNotifier extends StateNotifier<RecordingState> {
  final HeatmapDatabase db;
  final WifiInfoService wifiService;
  final PingService pingService;

  final _positionService = PositionTrackingService();
  final _floorService = FloorDetectionService();

  StreamSubscription<Offset>? _positionSub;
  StreamSubscription<int>? _floorSub;
  Stopwatch? _stopwatch;
  bool _tickRunning = false;

  HeatmapRecordingNotifier({
    required this.db,
    required this.wifiService,
    required this.pingService,
  }) : super(const RecordingState());

  Future<void> startRecording() async {
    // Keep screen on during recording
    WakelockPlus.enable();

    // Read calibrated step length
    final stepLen = await getStepLength();
    _positionService.stepLength = stepLen;

    final sessionId = const Uuid().v4();
    final now = DateTime.now();
    final session = HeatmapSession(
      id: sessionId,
      name: 'Survey ${now.month}/${now.day} ${now.hour}:${now.minute.toString().padLeft(2, '0')}',
      createdAt: now,
      stepLength: stepLen,
    );

    await db.createSession(session);

    _positionService.start();
    _floorService.start();

    // Listen to position updates (store subscription for proper cleanup)
    _positionSub = _positionService.positionStream.listen((offset) {
      if (mounted) {
        state = state.copyWith(
          x: offset.dx,
          y: offset.dy,
          stepCount: _positionService.stepCount,
          headingDeg: _positionService.headingDeg,
          confidenceRadius: _positionService.confidenceRadius,
        );
      }
    });

    _floorSub = _floorService.floorStream.listen((floor) {
      if (mounted) {
        state = state.copyWith(floor: floor);
      }
    });

    _stopwatch = Stopwatch()..start();

    state = RecordingState(
      phase: RecordingPhase.recording,
      session: session,
    );

    _startTicking();
  }

  void _startTicking() {
    _tickRunning = true;
    _tick();
  }

  Future<void> _tick() async {
    while (_tickRunning && mounted && state.phase == RecordingPhase.recording) {
      // Update elapsed + sensor availability
      if (_stopwatch != null) {
        state = state.copyWith(
          elapsed: _stopwatch!.elapsed,
          hasAccelerometer: _positionService.hasAccelerometer,
          hasGyroscope: _positionService.hasGyroscope,
          hasCompass: _positionService.hasCompass,
          hasBarometer: _floorService.hasBarometer,
        );
      }

      // Collect WiFi + ping data
      try {
        final results = await Future.wait([
          wifiService.getCurrentWifiInfo(),
          pingService.measureLatency(count: 2).catchError(
            (_) => const PingResult(
                averageLatency: null, packetLoss: 100, jitter: null),
          ),
        ]);

        final wifi = results[0] as WifiInfo?;
        final ping = results[1] as PingResult;

        if (wifi != null && state.session != null && mounted) {
          final point = HeatmapPoint(
            sessionId: state.session!.id,
            x: state.x,
            y: state.y,
            floor: state.floor,
            rssi: wifi.rssi,
            ssid: wifi.ssid,
            bssid: wifi.bssid,
            frequency: wifi.frequency ?? 0,
            latency: ping.averageLatency,
            packetLoss: ping.packetLoss,
            jitter: ping.jitter,
            timestamp: DateTime.now(),
          );

          await db.addPoint(point);

          if (mounted) {
            state = state.copyWith(
              points: [...state.points, point],
              currentRssi: wifi.rssi,
              currentRssiEstimated: wifi.rssiEstimated,
            );
          }

          debugPrint(
              '[HEATMAP] Point #${state.points.length}  '
              'pos=(${state.x.toStringAsFixed(1)}, ${state.y.toStringAsFixed(1)})  '
              'rssi=${wifi.rssi} dBm  floor=${state.floor}');
        }
      } catch (e) {
        debugPrint('[HEATMAP] Tick error: $e');
      }

      await Future.delayed(const Duration(seconds: 1));
    }
  }

  void pauseRecording() {
    _tickRunning = false;
    _stopwatch?.stop();
    _positionSub?.cancel();
    _positionSub = null;
    _floorSub?.cancel();
    _floorSub = null;
    _positionService.stop();
    _floorService.stop();
    state = state.copyWith(phase: RecordingPhase.paused);
  }

  void resumeRecording() {
    _positionService.start();
    _floorService.start();

    // Re-subscribe to position and floor streams
    _positionSub = _positionService.positionStream.listen((offset) {
      if (mounted) {
        state = state.copyWith(
          x: offset.dx,
          y: offset.dy,
          stepCount: _positionService.stepCount,
          headingDeg: _positionService.headingDeg,
          confidenceRadius: _positionService.confidenceRadius,
        );
      }
    });
    _floorSub = _floorService.floorStream.listen((floor) {
      if (mounted) {
        state = state.copyWith(floor: floor);
      }
    });

    _stopwatch?.start();
    state = state.copyWith(phase: RecordingPhase.recording);
    _startTicking();
  }

  /// Stop sensors and return whether loop closure is available.
  /// Does NOT reset state yet — call [finalize] after the user decides.
  StopResult stopRecording() {
    _tickRunning = false;
    _stopwatch?.stop();
    _positionService.stop();
    _floorService.stop();
    WakelockPlus.disable();

    final nearStart = DriftCorrectionService.isNearStart(state.x, state.y);
    final dist = DriftCorrectionService.distanceToStart(state.x, state.y);

    state = state.copyWith(phase: RecordingPhase.paused);

    return StopResult(
      canLoopClose: nearStart && state.points.length >= 3,
      distanceToStart: dist,
      sessionId: state.session?.id,
    );
  }

  /// Apply loop closure correction, update DB, then reset state.
  Future<void> applyLoopClosure() async {
    if (state.points.isEmpty || state.session == null) {
      state = const RecordingState();
      return;
    }

    final corrected = DriftCorrectionService.applyLoopClosure(state.points);
    await db.updatePointPositions(corrected);

    debugPrint('[HEATMAP] Loop closure applied — ${corrected.length} points corrected');

    state = const RecordingState();
  }

  /// Finalize without loop closure — just reset state.
  void finalize() {
    state = const RecordingState();
  }

  @override
  void dispose() {
    _tickRunning = false;
    _stopwatch?.stop();
    _positionSub?.cancel();
    _floorSub?.cancel();
    _positionService.dispose();
    _floorService.dispose();
    WakelockPlus.disable();
    super.dispose();
  }
}

/// Result of stopping a recording — holds info for the loop closure prompt.
class StopResult {
  final bool canLoopClose;
  final double distanceToStart;
  final String? sessionId;

  const StopResult({
    required this.canLoopClose,
    required this.distanceToStart,
    this.sessionId,
  });
}
