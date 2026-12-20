import 'dart:async';
import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../../../data/services/wifi_info_service.dart';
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
    final sessions = await _db.getSessions();
    if (mounted) state = sessions;
  }

  Future<void> deleteSession(String id) async {
    await _db.deleteSession(id);
    if (mounted) state = state.where((s) => s.id != id).toList();
  }
}

// ── Recording state ──

enum RecordingPhase { idle, recording, paused }

class RecordingState {
  final RecordingPhase phase;
  final HeatmapSession? session;
  final List<HeatmapPoint> points;

  /// Position in meters from the start, x to the east and y to the north.
  final double x;
  final double y;
  final int floor;
  final int stepCount;
  final double distanceWalked;
  final double headingDeg;
  final Duration elapsed;

  /// How far the real position may be from ([x], [y]), in meters.
  final double accuracyRadius;

  // Sensors the phone has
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
    this.distanceWalked = 0,
    this.headingDeg = 0,
    this.elapsed = Duration.zero,
    this.accuracyRadius = 0.5,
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
    double? distanceWalked,
    double? headingDeg,
    Duration? elapsed,
    double? accuracyRadius,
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
      distanceWalked: distanceWalked ?? this.distanceWalked,
      headingDeg: headingDeg ?? this.headingDeg,
      elapsed: elapsed ?? this.elapsed,
      accuracyRadius: accuracyRadius ?? this.accuracyRadius,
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
  );
});

/// Records a survey: once per second the signal and the position at that
/// moment are stored as one point.
class HeatmapRecordingNotifier extends StateNotifier<RecordingState> {
  final HeatmapDatabase db;
  final WifiInfoService wifiService;
  final PositionTrackingService _positionService;
  final FloorDetectionService? _floorService;
  final Duration _sampleInterval;
  final void Function(bool on) _keepScreenOn;

  StreamSubscription<Offset>? _positionSub;
  StreamSubscription<int>? _floorSub;
  final _stopwatch = Stopwatch();

  /// Goes up whenever recording starts, pauses or ends. A loop that belongs to
  /// an older run sees that and stops, so there is never more than one.
  int _run = 0;

  /// True from the start of a survey until it is saved or discarded.
  bool _active = false;

  /// The reading being taken right now.
  Future<void>? _reading;

  HeatmapRecordingNotifier({
    required this.db,
    required this.wifiService,
    PositionTrackingService? positionService,
    bool trackFloors = PlatformCapabilities.enableMultiFloor,
    Duration sampleInterval = const Duration(seconds: 1),
    void Function(bool on)? keepScreenOn,
  })  : _positionService = positionService ?? PositionTrackingService(),
        _floorService = trackFloors ? FloorDetectionService() : null,
        _sampleInterval = sampleInterval,
        _keepScreenOn =
            keepScreenOn ?? ((on) => WakelockPlus.toggle(enable: on)),
        super(const RecordingState());

  Future<void> startRecording() async {
    if (_active) return;
    _active = true;
    final run = ++_run;
    _keepScreenOn(true);

    final double stepLength;
    final HeatmapSession session;
    try {
      stepLength = await getStepLength();
      final now = DateTime.now();
      session = HeatmapSession(
        id: const Uuid().v4(),
        name: 'Survey ${now.month}/${now.day} '
            '${now.hour}:${now.minute.toString().padLeft(2, '0')}',
        createdAt: now,
        stepLength: stepLength,
      );
      await db.createSession(session);
    } catch (_) {
      _keepScreenOn(false);
      _reset();
      rethrow;
    }

    // The user may have left the screen in the meantime.
    if (run != _run || !mounted) {
      await db.deleteSession(session.id);
      return;
    }

    _positionSub = _positionService.positionStream.listen((_) {
      if (mounted) _showPosition();
    });
    _floorSub = _floorService?.floorStream.listen((floor) {
      if (mounted) state = state.copyWith(floor: floor);
    });
    _positionService.stepLength = stepLength;
    _positionService.start();
    _floorService?.start();
    _stopwatch
      ..reset()
      ..start();

    state = RecordingState(phase: RecordingPhase.recording, session: session);
    unawaited(_recordLoop(run));
  }

  void pauseRecording() {
    if (state.phase != RecordingPhase.recording) return;
    _run++;
    _stopwatch.stop();
    _positionService.pause();
    state = state.copyWith(phase: RecordingPhase.paused);
  }

  /// Go on from the position where the survey was paused.
  void resumeRecording() {
    if (state.phase != RecordingPhase.paused || !_active) return;
    final run = ++_run;
    _stopwatch.start();
    _positionService.resume();
    state = state.copyWith(phase: RecordingPhase.recording);
    unawaited(_recordLoop(run));
  }

  bool _isCurrent(int run) => run == _run && mounted;

  Future<void> _recordLoop(int run) async {
    while (_isCurrent(run)) {
      final took = Stopwatch()..start();
      final reading = _takeReading(run);
      _reading = reading;
      await reading;
      final rest = _sampleInterval - took.elapsed;
      await Future<void>.delayed(rest.isNegative ? Duration.zero : rest);
    }
  }

  Future<void> _takeReading(int run) async {
    try {
      final wifi = await wifiService.getCurrentWifiInfo();
      if (!_isCurrent(run)) return;

      // Position and signal belong to the same moment. Nothing is waited for
      // in between.
      final position = _positionService.position;
      final session = state.session!;
      final point = wifi == null
          ? HeatmapPoint.noConnection(
              sessionId: session.id,
              x: position.dx,
              y: position.dy,
              floor: state.floor,
              timestamp: DateTime.now(),
            )
          : HeatmapPoint(
              sessionId: session.id,
              x: position.dx,
              y: position.dy,
              floor: state.floor,
              rssi: wifi.rssi,
              ssid: wifi.ssid,
              bssid: wifi.bssid,
              frequency: wifi.frequency ?? 0,
              timestamp: DateTime.now(),
            );

      final id = await db.addPoint(point);
      if (!mounted || state.session?.id != session.id) return;
      state = state.copyWith(
        points: [...state.points, point.copyWith(id: id)],
        elapsed: _stopwatch.elapsed,
      );
      _showPosition();
    } catch (e) {
      debugPrint('[HEATMAP] Reading failed: $e');
    }
  }

  void _showPosition() {
    final position = _positionService.position;
    state = state.copyWith(
      x: position.dx,
      y: position.dy,
      stepCount: _positionService.stepCount,
      distanceWalked: _positionService.distanceWalked,
      headingDeg: _positionService.headingDeg,
      accuracyRadius: _positionService.accuracyRadius,
      hasAccelerometer: _positionService.hasAccelerometer,
      hasGyroscope: _positionService.hasGyroscope,
      hasCompass: _positionService.hasCompass,
      hasBarometer: _floorService?.hasBarometer ?? false,
    );
  }

  /// Stop measuring. The survey stays open until [applyLoopClosure],
  /// [finalize] or [discard] is called.
  Future<StopResult> stopRecording() async {
    await _stopMeasuring();
    state = state.copyWith(phase: RecordingPhase.paused);
    return StopResult(
      canLoopClose: state.points.length >= 3 &&
          DriftCorrectionService.canClose(
            state.x,
            state.y,
            walked: state.distanceWalked,
          ),
      distanceToStart: DriftCorrectionService.distanceToStart(state.x, state.y),
    );
  }

  /// Move the path so that its end lands on the start, then close the survey.
  Future<void> applyLoopClosure() async {
    await db.updatePointPositions(DriftCorrectionService.applyLoopClosure(
      state.points,
      endX: state.x,
      endY: state.y,
    ));
    await finalize();
  }

  /// Close the survey as it was recorded. One without any reading is not kept.
  Future<void> finalize() async {
    final session = state.session;
    if (session != null && state.points.isEmpty) {
      await db.deleteSession(session.id);
    }
    _reset();
  }

  /// Stop measuring and delete the survey.
  Future<void> discard() async {
    await _stopMeasuring();
    final session = state.session;
    if (session != null) await db.deleteSession(session.id);
    _reset();
  }

  Future<void> _stopMeasuring() async {
    _run++;
    _stopwatch.stop();
    _positionService.stop();
    _floorService?.stop();
    unawaited(_positionSub?.cancel());
    _positionSub = null;
    unawaited(_floorSub?.cancel());
    _floorSub = null;
    _keepScreenOn(false);
    // A point that is being stored belongs to the survey too.
    await _reading;
  }

  void _reset() {
    _active = false;
    if (mounted) state = const RecordingState();
  }

  @override
  void dispose() {
    _run++;
    _stopwatch.stop();
    _positionSub?.cancel();
    _floorSub?.cancel();
    _positionService.dispose();
    _floorService?.dispose();
    if (_active) _keepScreenOn(false);
    super.dispose();
  }
}

/// What the user can decide after stopping a survey.
class StopResult {
  /// Whether the walk seems to have ended where it began.
  final bool canLoopClose;

  /// Gap between the end and the start, in meters.
  final double distanceToStart;

  const StopResult({
    required this.canLoopClose,
    required this.distanceToStart,
  });
}
