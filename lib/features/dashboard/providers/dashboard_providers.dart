import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/services/wifi_info_service.dart';
import '../../../data/services/ping_service.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/models/ping_result.dart';
import '../../heatmap/providers/heatmap_providers.dart';
import 'metric_history.dart';

export 'metric_history.dart' show computeStabilityScore;

// Service singletons
final wifiInfoServiceProvider = Provider((ref) => WifiInfoService());
final pingServiceProvider = Provider((ref) => PingService());

// ── Measuring ──

/// Everything that is known after one round of measuring.
class LiveTick {
  final WifiInfo? wifi;
  final PingResult ping;
  final double? packetLoss;
  final MetricHistory history;

  /// Rounds in a row without a WiFi connection.
  final int roundsWithoutWifi;

  const LiveTick({
    required this.wifi,
    required this.ping,
    required this.packetLoss,
    required this.history,
    required this.roundsWithoutWifi,
  });
}

/// The last round. Null before the first one is done.
final liveTickProvider =
    StateNotifierProvider<LiveMeasurement, LiveTick?>((ref) {
  final measurement = LiveMeasurement(
    wifiService: ref.watch(wifiInfoServiceProvider),
    pingService: ref.watch(pingServiceProvider),
  );
  // A survey takes its own readings, so nothing else measures while one is
  // open.
  ref.listen(
    heatmapRecordingProvider
        .select((survey) => survey.phase != RecordingPhase.idle),
    (_, surveyOpen) => measurement.surveyOpen = surveyOpen,
    fireImmediately: true,
  );
  return measurement;
});

/// Reads the WiFi and sends 3 pings, a new round every 3 seconds.
///
/// Rests while the app is not on the screen and while a survey is open.
class LiveMeasurement extends StateNotifier<LiveTick?> {
  static const _interval = Duration(seconds: 3);
  static const _pingsPerRound = 3;

  final WifiInfoService wifiService;
  final PingService pingService;

  final _packetLoss = PacketLossWindow();

  /// Goes up with every start and stop, so that an older loop ends itself.
  int _run = 0;
  bool _running = false;
  bool _hidden = false;
  bool _surveyOpen = false;

  // Listens by itself and not through a provider: providers pass changes on
  // with the next frame, and a hidden app has no frames.
  late final AppLifecycleListener _lifecycle;

  LiveMeasurement({required this.wifiService, required this.pingService})
      : super(null) {
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        _startOrStop();
      },
      onShow: () {
        _hidden = false;
        _startOrStop();
      },
    );
    _startOrStop();
  }

  set surveyOpen(bool open) {
    _surveyOpen = open;
    _startOrStop();
  }

  void _startOrStop() {
    final shouldRun = !_hidden && !_surveyOpen;
    if (shouldRun == _running) return;
    _running = shouldRun;
    _run++;
    if (shouldRun) unawaited(_loop(_run));
  }

  bool _isCurrent(int run) => run == _run && mounted;

  Future<void> _loop(int run) async {
    while (_isCurrent(run)) {
      final took = Stopwatch()..start();
      await _measure(run);
      final rest = _interval - took.elapsed;
      await Future<void>.delayed(rest.isNegative ? Duration.zero : rest);
    }
  }

  Future<void> _measure(int run) async {
    WifiInfo? wifi;
    try {
      wifi = await wifiService.getCurrentWifiInfo();
    } catch (_) {
      // Counts as no connection.
    }
    if (!_isCurrent(run)) return;

    // Over mobile data the pings would say nothing about the WiFi.
    var ping = PingResult.notMeasured;
    if (wifi != null && wifi.inUse) {
      try {
        ping = await pingService.measureLatency(count: _pingsPerRound);
      } catch (_) {
        ping = const PingResult.noAnswer(_pingsPerRound);
      }
    }
    if (!_isCurrent(run)) return;

    final last = state;
    if (wifi?.ssid != last?.wifi?.ssid) _packetLoss.clear();
    _packetLoss.add(ping);
    final packetLoss = ping.sent == 0 ? null : _packetLoss.percent;
    state = LiveTick(
      wifi: wifi,
      ping: ping,
      packetLoss: packetLoss,
      history: (last?.history ?? const MetricHistory()).add(
        signal: wifi?.rssi.toDouble(),
        latency: ping.averageLatency,
        jitter: ping.jitter,
        rxSpeed: wifi?.rxLinkSpeed,
        txSpeed: wifi?.txLinkSpeed,
        packetLoss: packetLoss,
      ),
      roundsWithoutWifi:
          wifi == null ? (last?.roundsWithoutWifi ?? 0) + 1 : 0,
    );
  }

  @override
  void dispose() {
    _run++;
    _lifecycle.dispose();
    super.dispose();
  }
}

// ── Channel congestion ──

// Read once in 30 seconds, because Android allows 4 scans in 2 minutes.
final channelCongestionProvider =
    StateNotifierProvider<CongestionNotifier, AsyncValue<int?>>((ref) {
  final notifier = CongestionNotifier(ref.watch(wifiInfoServiceProvider));
  ref.listen(liveTickProvider, (_, _) => notifier.maybeScan());
  return notifier;
});

class CongestionNotifier extends StateNotifier<AsyncValue<int?>> {
  final WifiInfoService _wifiService;
  DateTime? _lastScan;
  static const _scanInterval = Duration(seconds: 30);

  CongestionNotifier(this._wifiService) : super(const AsyncValue.loading());

  Future<void> maybeScan() async {
    final now = DateTime.now();
    if (_lastScan != null && now.difference(_lastScan!) < _scanInterval) return;
    _lastScan = now;
    try {
      final result = await _wifiService.getChannelCongestion();
      if (mounted) state = AsyncValue.data(result);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }
}
