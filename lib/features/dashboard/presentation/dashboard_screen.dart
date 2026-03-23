import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/models/ping_result.dart';
import '../../../core/utils/signal_utils.dart';
import '../providers/dashboard_providers.dart';

import 'widgets/signal_hero.dart';
import 'widgets/live_metric_card.dart';
import 'widgets/explanation_sheet.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wifiAsync = ref.watch(liveWifiInfoProvider);
    final pingAsync = ref.watch(livePingProvider);
    final signalHistory = ref.watch(signalHistoryProvider);
    final latencyHistory = ref.watch(latencyHistoryProvider);
    final jitterHistory = ref.watch(jitterHistoryProvider);
    final rxHistory = ref.watch(rxSpeedHistoryProvider);
    final txHistory = ref.watch(txSpeedHistoryProvider);
    final pktLossHistory = ref.watch(packetLossHistoryProvider);
    final stabilityScore = ref.watch(stabilityScoreProvider);
    final stabilityHistory = ref.watch(stabilityHistoryProvider);
    final nullTicks = ref.watch(nullWifiTickCountProvider);

    return wifiAsync.when(
      data: (wifi) {
        if (wifi == null) {
          // Grace period: show loading until 2 consecutive null ticks
          if (nullTicks < 2) {
            return const _LoadingView();
          }
          // Check if ping data is available — if so, show dashboard
          // with partial data (WiFi info unavailable but network works).
          // This handles iOS where WiFi RSSI may not be accessible.
          final hasPingData = pingAsync.valueOrNull != null;
          if (!hasPingData) {
            return const _DisconnectedView();
          }
          return _ConnectedDashboard(
            wifi: null,
            pingAsync: pingAsync,
            signalHistory: signalHistory,
            latencyHistory: latencyHistory,
            jitterHistory: jitterHistory,
            rxHistory: rxHistory,
            txHistory: txHistory,
            pktLossHistory: pktLossHistory,
            stabilityScore: stabilityScore,
            stabilityHistory: stabilityHistory,
          );
        }
        return _ConnectedDashboard(
          wifi: wifi,
          pingAsync: pingAsync,
          signalHistory: signalHistory,
          latencyHistory: latencyHistory,
          jitterHistory: jitterHistory,
          rxHistory: rxHistory,
          txHistory: txHistory,
          pktLossHistory: pktLossHistory,
          stabilityScore: stabilityScore,
          stabilityHistory: stabilityHistory,
        );
      },
      loading: () => const _LoadingView(),
      error: (_, _) => const _DisconnectedView(),
    );
  }
}

class _ConnectedDashboard extends StatelessWidget {
  final WifiInfo? wifi;
  final AsyncValue<PingResult> pingAsync;
  final List<double?> signalHistory;
  final List<double?> latencyHistory;
  final List<double?> jitterHistory;
  final List<double?> rxHistory;
  final List<double?> txHistory;
  final List<double?> pktLossHistory;
  final double? stabilityScore;
  final List<double?> stabilityHistory;

  const _ConnectedDashboard({
    required this.wifi,
    required this.pingAsync,
    required this.signalHistory,
    required this.latencyHistory,
    required this.jitterHistory,
    required this.rxHistory,
    required this.txHistory,
    required this.pktLossHistory,
    required this.stabilityScore,
    required this.stabilityHistory,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Network badge with frequency band
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: _NetworkBadge(
              ssid: wifi?.ssid ?? 'Connected',
              frequency: wifi?.frequency,
            ),
          ),
          // Signal hero — hide when signal data is unavailable
          // (iOS with signalStrength=0 returns rssi=-100 estimated)
          if (wifi != null && !(wifi!.rssiEstimated && wifi!.rssi <= -100))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SignalHero(
                rssi: wifi!.rssi,
                rssiEstimated: wifi!.rssiEstimated,
                frequency: wifi!.frequency,
                signalHistory: signalHistory,
              ),
            ),
          const SizedBox(height: 16),
          // Row 1: Latency + Stability
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: pingAsync.when(
                    data: (ping) {
                      final latColor = _latencyColor(ping.averageLatency);
                      return LiveMetricCard(
                        label: 'Latency',
                        value: ping.averageLatency?.toStringAsFixed(0) ?? '--',
                        unit: 'ms',
                        color: latColor,
                        colorForValue: _latencyColor,
                        history: latencyHistory,
                        isLive: true,
                        buildExplanation: () => _latencyExplanation(ping.averageLatency),
                      );
                    },
                    loading: () => LiveMetricCard(
                      label: 'Latency',
                      value: '--',
                      unit: 'ms',
                      color: const Color(0xFF00C853),
                      colorForValue: _latencyColor,
                      isLive: false,
                    ),
                    error: (_, _) => LiveMetricCard(
                      label: 'Latency',
                      value: '--',
                      unit: 'ms',
                      color: const Color(0xFF00C853),
                      colorForValue: _latencyColor,
                      isLive: false,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildStabilityCard(),
                ),
              ],
            ),
            ),
          ),
          // Row 2: Rx Speed + Tx Speed (Android only — iOS has no link speed APIs)
          if (PlatformCapabilities.hasLinkSpeed) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildRxCard(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildTxCard(),
                  ),
                ],
              ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          // Row 3: Jitter + Packet Loss
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: pingAsync.when(
                    data: (ping) {
                      final jitColor = _jitterColor(ping.jitter);
                      return LiveMetricCard(
                        label: 'Jitter',
                        value: ping.jitter?.toStringAsFixed(1) ?? '--',
                        unit: 'ms',
                        color: jitColor,
                        colorForValue: _jitterColor,
                        history: jitterHistory,
                        isLive: true,
                        buildExplanation: () => _jitterExplanation(ping.jitter),
                      );
                    },
                    loading: () => LiveMetricCard(
                      label: 'Jitter',
                      value: '--',
                      unit: 'ms',
                      color: const Color(0xFF00C853),
                      colorForValue: _jitterColor,
                      isLive: false,
                    ),
                    error: (_, _) => LiveMetricCard(
                      label: 'Jitter',
                      value: '--',
                      unit: 'ms',
                      color: const Color(0xFF00C853),
                      colorForValue: _jitterColor,
                      isLive: false,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: pingAsync.when(
                    data: (ping) => _buildPacketLossCard(ping.packetLoss),
                    loading: () => LiveMetricCard(
                      label: 'Pkt Loss',
                      value: '--',
                      unit: '%',
                      color: const Color(0xFF00C853),
                      colorForValue: _packetLossColor,
                      isLive: false,
                    ),
                    error: (_, _) => LiveMetricCard(
                      label: 'Pkt Loss',
                      value: '--',
                      unit: '%',
                      color: const Color(0xFF00C853),
                      colorForValue: _packetLossColor,
                      isLive: false,
                    ),
                  ),
                ),
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRxCard() {
    final rx = wifi?.rxLinkSpeed;
    final rxColor = _linkSpeedColor(rx);
    return LiveMetricCard(
      label: 'Rx Speed',
      value: rx?.toStringAsFixed(0) ?? '--',
      unit: 'Mbps',
      color: rxColor,
      colorForValue: _linkSpeedColor,
      history: rxHistory,
      isLive: true,
      buildExplanation: () => _rxExplanation(rx),
    );
  }

  Widget _buildTxCard() {
    final tx = wifi?.txLinkSpeed;
    final txColor = _linkSpeedColor(tx);
    return LiveMetricCard(
      label: 'Tx Speed',
      value: tx?.toStringAsFixed(0) ?? '--',
      unit: 'Mbps',
      color: txColor,
      colorForValue: _linkSpeedColor,
      history: txHistory,
      isLive: true,
      buildExplanation: () => _txExplanation(tx),
    );
  }

  Widget _buildPacketLossCard(double packetLoss) {
    final color = _packetLossColor(packetLoss);
    return LiveMetricCard(
      label: 'Pkt Loss',
      value: packetLoss.toStringAsFixed(0),
      unit: '%',
      color: color,
      colorForValue: _packetLossColor,
      history: pktLossHistory,
      isLive: true,
      buildExplanation: () => _packetLossExplanation(packetLoss),
    );
  }

  Widget _buildStabilityCard() {
    final score = stabilityScore;
    if (score == null) {
      // Still collecting data — show progress
      final ticks = stabilityHistory.length;
      return _StabilityCollectingCard(ticks: ticks);
    }
    final color = _stabilityColor(score);
    final latency = pingAsync.valueOrNull?.averageLatency;
    return LiveMetricCard(
      label: 'Stability',
      value: score.toStringAsFixed(0),
      unit: '/100',
      color: color,
      colorForValue: _stabilityColor,
      history: stabilityHistory,
      isLive: true,
      buildExplanation: () => _stabilityExplanation(
        score,
        rssi: wifi?.rssi,
        latency: latency,
      ),
    );
  }
}

class _StabilityCollectingCard extends StatelessWidget {
  final int ticks;
  const _StabilityCollectingCard({required this.ticks});

  @override
  Widget build(BuildContext context) {
    // Need 3 ticks for first score
    final dots = ticks.clamp(0, 3);
    final hint = ticks == 0
        ? 'Waiting for data...'
        : 'Collecting $ticks/3...';

    // Matches LiveMetricCard layout exactly: bar(24) + pb(10) + label + gap(5) + value(26h) + gap(4) + minmax(10h)
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x0F000000)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Progress dots — same height as MiniBarChart (24) + bottom padding (10)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(
              height: 24,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(3, (i) {
                  final filled = i < dots;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Container(
                      width: 6,
                      height: filled ? 16 : 8,
                      decoration: BoxDecoration(
                        color: filled
                            ? const Color(0xFF0099FF).withValues(alpha: 0.5)
                            : const Color(0xFF0099FF).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          // Label — matches LiveMetricCard label row
          Text(
            'STABILITY',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1A1A2E).withValues(alpha: 0.55),
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 5),
          // Hint text — same font size as value area (26px height)
          SizedBox(
            height: 26,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                hint,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF0099FF).withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
          // Placeholder for min/max line — matches LiveMetricCard
          const SizedBox(height: 4),
          Text(
            ' ',
            style: TextStyle(fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Color(0xFF0099FF)),
          SizedBox(height: 16),
          Text(
            'Measuring WiFi...',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Color(0xFF9E9E9E),
            ),
          ),
        ],
      ),
    );
  }
}

class _DisconnectedView extends StatelessWidget {
  const _DisconnectedView();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Network badge
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: _NetworkBadge(ssid: 'Not connected', isDisconnected: true),
          ),
        ),
        // Empty state
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0099FF).withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.wifi_off_rounded,
                      size: 56,
                      color: const Color(0xFF0099FF).withValues(alpha: 0.4),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'No WiFi Connection',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1A1A2E),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Connect to a WiFi network to start\nmeasuring signal quality and more.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── Color functions ──

Color _latencyColor(double? latency) {
  if (latency == null) return const Color(0xFF00C853);
  if (latency < 20) return const Color(0xFF00C853);
  if (latency < 50) return const Color(0xFF64DD17);
  if (latency < 100) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _jitterColor(double? jitter) {
  if (jitter == null) return const Color(0xFF00C853);
  if (jitter < 5) return const Color(0xFF00C853);
  if (jitter < 15) return const Color(0xFF64DD17);
  if (jitter < 30) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _linkSpeedColor(double? speed) {
  if (speed == null) return const Color(0xFF00C853);
  if (speed >= 300) return const Color(0xFF00C853);
  if (speed >= 100) return const Color(0xFF64DD17);
  if (speed >= 50) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _packetLossColor(double? loss) {
  if (loss == null) return const Color(0xFF00C853);
  if (loss <= 0) return const Color(0xFF00C853);
  if (loss < 2) return const Color(0xFF64DD17);
  if (loss < 5) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _stabilityColor(double? score) {
  if (score == null) return const Color(0xFF00C853);
  if (score >= 80) return const Color(0xFF00C853);
  if (score >= 60) return const Color(0xFF64DD17);
  if (score >= 40) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

// ── Explanation functions ──

List<ExplanationItem> _latencyExplanation(double? latency) {
  final items = <ExplanationItem>[
    richLine([
      plain('Latency (ping) measures how long it takes data to travel '
          'to a server and back. Lower is better.'),
    ]),
  ];
  if (latency != null) {
    items.add(ExplanationGauge(
      value: latency,
      min: 0,
      max: 200,
      unit: 'ms',
      zones: const [
        GaugeZone(start: 0, end: 20, color: Color(0xFF00C853), label: 'Excellent'),
        GaugeZone(start: 20, end: 50, color: Color(0xFF64DD17), label: 'Good'),
        GaugeZone(start: 50, end: 100, color: Color(0xFFFF9100), label: 'Fair'),
        GaugeZone(start: 100, end: 200, color: Color(0xFFFF5252), label: 'Poor'),
      ],
    ));
    final val = latency.toStringAsFixed(0);
    if (latency < 20) {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your latency is excellent. Online gaming, video calls, '
            'and real-time apps will feel very responsive.'),
      ]));
    } else if (latency < 50) {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your latency is good. Video calls and most online activities will work smoothly.'),
      ]));
    } else if (latency < 100) {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your latency is moderate. Browsing and streaming are fine, '
            'but video calls may have a slight delay.'),
      ]));
    } else {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your latency is high. You may notice delays in video calls '
            'and sluggish web browsing. Try moving closer to your router.'),
      ]));
    }
  }
  return items;
}

List<ExplanationItem> _jitterExplanation(double? jitter) {
  final items = <ExplanationItem>[
    richLine([
      plain('Jitter measures how consistent your connection is. It\'s the '
          'variation in latency between packets. Lower means more stable.'),
    ]),
  ];
  if (jitter != null) {
    items.add(ExplanationGauge(
      value: jitter,
      min: 0,
      max: 60,
      unit: 'ms',
      zones: const [
        GaugeZone(start: 0, end: 5, color: Color(0xFF00C853), label: 'Excellent'),
        GaugeZone(start: 5, end: 15, color: Color(0xFF64DD17), label: 'Good'),
        GaugeZone(start: 15, end: 30, color: Color(0xFFFF9100), label: 'Fair'),
        GaugeZone(start: 30, end: 60, color: Color(0xFFFF5252), label: 'Poor'),
      ],
    ));
    final val = jitter.toStringAsFixed(1);
    if (jitter < 5) {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your jitter is very low. Video calls will be smooth and audio won\'t cut out.'),
      ]));
    } else if (jitter < 15) {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your jitter is moderate. Most activities work fine, '
            'but you might notice occasional stutters.'),
      ]));
    } else if (jitter < 30) {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your jitter is noticeable. Video calls may have choppy audio.'),
      ]));
    } else {
      items.add(richLine([
        plain('At '), highlight('$val ms'),
        plain(', your jitter is high. Expect choppy video calls and buffering. '
            'This often indicates WiFi interference or a congested network.'),
      ]));
    }
  }
  return items;
}

List<ExplanationItem> _rxExplanation(double? rx) {
  final items = <ExplanationItem>[
    richLine([
      plain('Rx (receive) link speed is the maximum rate your device can '
          'receive data from your WiFi router right now.'),
    ]),
  ];
  if (rx != null && rx > 0) {
    items.add(ExplanationGauge(
      value: rx,
      min: 0,
      max: 600,
      unit: 'Mbps',
      zones: const [
        GaugeZone(start: 0, end: 50, color: Color(0xFFFF5252), label: 'Poor'),
        GaugeZone(start: 50, end: 100, color: Color(0xFFFF9100), label: 'Fair'),
        GaugeZone(start: 100, end: 300, color: Color(0xFF64DD17), label: 'Good'),
        GaugeZone(start: 300, end: 600, color: Color(0xFF00C853), label: 'Excellent'),
      ],
    ));
    final val = rx.toStringAsFixed(0);
    final estimated = (rx * 0.6).toStringAsFixed(0);
    items.add(richLine([
      plain('Real-world throughput is typically '),
      highlight('50-70%'),
      plain(' of link speed. Your '),
      highlight('$val Mbps'),
      plain(' link can deliver roughly '),
      highlight('$estimated Mbps'),
      plain(' of actual data.'),
    ]));
    if (rx >= 300) {
      items.add(richLine([plain('This is an excellent link speed for streaming, gaming, and large downloads.')]));
    } else if (rx >= 100) {
      items.add(richLine([plain('This is a good link speed, suitable for most activities including HD streaming.')]));
    } else if (rx >= 50) {
      items.add(richLine([plain('This is moderate. Basic streaming works, but 4K video or large downloads may be slow.')]));
    } else {
      items.add(richLine([plain('This is low. Try moving closer to your router or switching to the 5 GHz band.')]));
    }
  }
  return items;
}

List<ExplanationItem> _txExplanation(double? tx) {
  final items = <ExplanationItem>[
    richLine([
      plain('Tx (transmit) link speed is the maximum rate your device can '
          'send data to your WiFi router. Usually lower than Rx because phones '
          'have smaller antennas and lower transmit power.'),
    ]),
  ];
  if (tx != null && tx > 0) {
    items.add(ExplanationGauge(
      value: tx,
      min: 0,
      max: 400,
      unit: 'Mbps',
      zones: const [
        GaugeZone(start: 0, end: 25, color: Color(0xFFFF5252), label: 'Poor'),
        GaugeZone(start: 25, end: 50, color: Color(0xFFFF9100), label: 'Fair'),
        GaugeZone(start: 50, end: 100, color: Color(0xFF64DD17), label: 'Good'),
        GaugeZone(start: 100, end: 400, color: Color(0xFF00C853), label: 'Excellent'),
      ],
    ));
    final val = tx.toStringAsFixed(0);
    if (tx >= 100) {
      items.add(richLine([
        plain('At '), highlight('$val Mbps'),
        plain(', upload-heavy tasks like video calls and cloud backups will work well.'),
      ]));
    } else if (tx >= 50) {
      items.add(richLine([
        plain('At '), highlight('$val Mbps'),
        plain(', most upload tasks work fine. Video calls should be smooth.'),
      ]));
    } else {
      items.add(richLine([
        plain('At '), highlight('$val Mbps'),
        plain(', uploads may feel slow. Video call quality could suffer.'),
      ]));
    }
  }
  return items;
}

List<ExplanationItem> _packetLossExplanation(double packetLoss) {
  final items = <ExplanationItem>[
    richLine([
      plain('Packet loss shows the percentage of data packets that '
          'don\'t reach their destination. Even small amounts matter.'),
    ]),
    ExplanationGauge(
      value: packetLoss,
      min: 0,
      max: 10,
      unit: '%',
      zones: const [
        GaugeZone(start: 0, end: 0.5, color: Color(0xFF00C853), label: 'Excellent'),
        GaugeZone(start: 0.5, end: 2, color: Color(0xFF64DD17), label: 'Good'),
        GaugeZone(start: 2, end: 5, color: Color(0xFFFF9100), label: 'Fair'),
        GaugeZone(start: 5, end: 10, color: Color(0xFFFF5252), label: 'Poor'),
      ],
    ),
  ];
  final val = packetLoss.toStringAsFixed(0);
  if (packetLoss <= 0) {
    items.add(richLine([
      highlight('0%'),
      plain(' packet loss is perfect. Your connection is reliable.'),
    ]));
  } else if (packetLoss < 2) {
    items.add(richLine([
      plain('At '), highlight('$val%'),
      plain(', loss is minimal. Most activities are unaffected.'),
    ]));
  } else if (packetLoss < 5) {
    items.add(richLine([
      plain('At '), highlight('$val%'),
      plain(', you may notice issues with video calls and online gaming.'),
    ]));
  } else {
    items.add(richLine([
      plain('At '), highlight('$val%'),
      plain(', packet loss is severe. Video calls will stutter and downloads may fail. '
          'Check for WiFi interference or try restarting your router.'),
    ]));
  }
  return items;
}

List<ExplanationItem> _stabilityExplanation(double? score, {int? rssi, double? latency}) {
  final items = <ExplanationItem>[
    richLine([
      plain('Stability measures how much your signal and latency '
          'fluctuate over time — not how good they are.'),
    ]),
    richLine([
      plain('A high score means your connection is predictable. '
          'A low score means it keeps changing, which causes '
          'stutters, buffering, and dropped calls.'),
    ]),
  ];
  if (score != null) {
    items.add(ExplanationGauge(
      value: score,
      min: 0,
      max: 100,
      unit: '/100',
      zones: const [
        GaugeZone(start: 0, end: 40, color: Color(0xFFFF5252), label: 'Poor'),
        GaugeZone(start: 40, end: 60, color: Color(0xFFFF9100), label: 'Fair'),
        GaugeZone(start: 60, end: 80, color: Color(0xFF64DD17), label: 'Good'),
        GaugeZone(start: 80, end: 100, color: Color(0xFF00C853), label: 'Excellent'),
      ],
    ));
    final s = score.toStringAsFixed(0);
    if (score >= 80) {
      items.add(richLine([
        plain('At '), highlight('$s/100'),
        plain(', your readings are very consistent. Video calls and gaming '
            'should work without interruptions.'),
      ]));
    } else if (score >= 60) {
      items.add(richLine([
        plain('At '), highlight('$s/100'),
        plain(', your connection is fairly predictable with occasional fluctuations.'),
      ]));
    } else if (score >= 40) {
      items.add(richLine([
        plain('At '), highlight('$s/100'),
        plain(', your signal or latency is jumping around. '
            'Try moving to a spot with a clearer line of sight to the router.'),
      ]));
    } else {
      items.add(richLine([
        plain('At '), highlight('$s/100'),
        plain(', your connection is erratic. '
            'Common causes: moving between rooms, microwave interference, '
            'or too many devices competing for bandwidth.'),
      ]));
    }
    // Contextual note when stable but weak
    final isWeakSignal = rssi != null && rssi < -70;
    final isHighLatency = latency != null && latency > 50;
    if (score >= 60 && (isWeakSignal || isHighLatency)) {
      final parts = <InlineSpan>[];
      if (isWeakSignal) {
        parts.addAll([plain('signal is weak ('), highlight('$rssi dBm'), plain(')')]);
      }
      if (isWeakSignal && isHighLatency) parts.add(plain(' and '));
      if (isHighLatency) {
        parts.addAll([plain('latency is high ('), highlight('${latency.toStringAsFixed(0)} ms'), plain(')')]);
      }
      items.add(richLine([
        plain('Note: your '),
        ...parts,
        plain(' — stability is high because the values are consistent, not because they are good.'),
      ]));
    }
  }
  return items;
}

List<ExplanationItem> _bandExplanation(int? frequency) {
  final band = frequency != null ? frequencyToBand(frequency) : 'Unknown';
  final items = <ExplanationItem>[
    richLine([
      plain('Your WiFi is using the '),
      highlight(band),
      plain(' frequency band.'),
    ]),
  ];
  if (frequency != null) {
    if (frequency >= 2400 && frequency <= 2500) {
      items.addAll([
        richLine([
          highlight('2.4 GHz'),
          plain(' has the longest range and best wall penetration, '
              'but it\'s the most congested band. Only 3 non-overlapping channels.'),
        ]),
        richLine([plain('Best for: far from router, through walls. Worst for: speed, congested apartments.')]),
      ]);
    } else if (frequency >= 5100 && frequency <= 5900) {
      items.addAll([
        richLine([
          highlight('5 GHz'),
          plain(' offers faster speeds and much less congestion than 2.4 GHz, '
              'with many non-overlapping channels. Range is shorter.'),
        ]),
        richLine([plain('Best for: speed, streaming, gaming. Worst for: far from router, through thick walls.')]),
      ]);
    } else if (frequency >= 5925 && frequency <= 7125) {
      items.addAll([
        richLine([
          highlight('6 GHz'),
          plain(' (WiFi 6E/7) is the newest band with the fastest speeds '
              'and virtually zero congestion. Very short range.'),
        ]),
        richLine([plain('Best for: maximum speed, close to router. Worst for: range, wall penetration.')]),
      ]);
    }
  }
  return items;
}

// ── Network badge ──

class _NetworkBadge extends StatelessWidget {
  final String ssid;
  final int? frequency;
  final bool isDisconnected;

  const _NetworkBadge({
    required this.ssid,
    this.frequency,
    this.isDisconnected = false,
  });

  void _showBandExplanation(BuildContext context) {
    final band = frequency != null ? frequencyToBand(frequency!) : 'Unknown';
    showExplanationSheet(
      context: context,
      title: 'Frequency Band',
      subtitle: band,
      subtitleColor: const Color(0xFF0099FF),
      items: _bandExplanation(frequency),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dotColor = isDisconnected
        ? const Color(0xFF9E9E9E)
        : const Color(0xFF00C853);
    final badgeColor = isDisconnected
        ? const Color(0xFF9E9E9E)
        : const Color(0xFF0099FF);

    final band = (!isDisconnected && frequency != null)
        ? frequencyToBand(frequency!)
        : null;

    return GestureDetector(
      onTap: isDisconnected ? null : () => _showBandExplanation(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: badgeColor.withValues(alpha: 0.06),
          border: Border.all(color: badgeColor.withValues(alpha: 0.12)),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              ssid,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: badgeColor,
              ),
            ),
            if (band != null) ...[
              Text(
                '  ·  $band',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: badgeColor.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: badgeColor.withValues(alpha: 0.4),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
