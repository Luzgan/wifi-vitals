import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/models/ping_result.dart';
import '../../../data/services/wifi_info_service.dart';
import '../../../core/utils/metric_scales.dart';
import '../../../core/utils/signal_utils.dart';
import '../providers/dashboard_providers.dart';
import '../providers/metric_history.dart';
import 'explanations.dart';
import 'widgets/connection_notices.dart';
import 'widgets/signal_hero.dart';
import 'widgets/live_metric_card.dart';
import 'widgets/explanation_sheet.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tick = ref.watch(liveTickProvider);
    if (tick == null) return const _LoadingView();

    final wifi = tick.wifi;
    if (wifi == null) {
      // One missed round can be a hiccup.
      return tick.roundsWithoutWifi < 2
          ? const _LoadingView()
          : const _DisconnectedView();
    }
    return _ConnectedDashboard(
      wifi: wifi,
      ping: tick.ping,
      packetLoss: tick.packetLoss,
      history: tick.history,
    );
  }
}

class _ConnectedDashboard extends StatelessWidget {
  final WifiInfo wifi;
  final PingResult ping;
  final double? packetLoss;
  final MetricHistory history;

  const _ConnectedDashboard({
    required this.wifi,
    required this.ping,
    required this.packetLoss,
    required this.history,
  });

  /// iPhones give -100 dBm when they don't know the signal.
  bool get _signalKnown => !wifi.rssiEstimated || wifi.rssi > -100;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Center(
      child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Network badge with frequency band
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: _NetworkBadge(
              ssid: wifi.ssid == WifiInfoService.unknownSsid
                  ? 'Connected'
                  : wifi.ssid,
              frequency: wifi.frequency,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ConnectionNotices(wifi: wifi),
          ),
          if (_signalKnown)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SignalHero(
                rssi: wifi.rssi,
                rssiEstimated: wifi.rssiEstimated,
                frequency: wifi.frequency,
                signalHistory: history.signal,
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
                  child: LiveMetricCard(
                    label: 'Latency',
                    value: ping.averageLatency?.toStringAsFixed(0),
                    unit: 'ms',
                    color: latencyScale.colorOf(ping.averageLatency),
                    colorForValue: latencyScale.colorOf,
                    history: history.latency,
                    buildExplanation: () => latencyExplanation(ping),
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
                  child: LiveMetricCard(
                    label: 'Jitter',
                    value: ping.jitter?.toStringAsFixed(1),
                    unit: 'ms',
                    color: jitterScale.colorOf(ping.jitter),
                    colorForValue: jitterScale.colorOf,
                    history: history.jitter,
                    buildExplanation: () => jitterExplanation(ping),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LiveMetricCard(
                    label: 'Packet loss',
                    value: packetLoss?.toStringAsFixed(0),
                    unit: '%',
                    color: packetLossScale.colorOf(packetLoss),
                    colorForValue: packetLossScale.colorOf,
                    history: history.packetLoss,
                    buildExplanation: () =>
                        packetLossExplanation(packetLoss, ping),
                  ),
                ),
              ],
            ),
            ),
          ),
        ],
      ),
      ),
      ),
    );
  }

  Widget _buildRxCard() {
    final rx = wifi.rxLinkSpeed;
    return LiveMetricCard(
      label: 'Receive',
      value: rx?.toStringAsFixed(0),
      unit: 'Mbps',
      color: receiveScale.colorOf(rx),
      colorForValue: receiveScale.colorOf,
      history: history.rxSpeed,
      buildExplanation: () => receiveExplanation(rx, rssi: wifi.rssi),
    );
  }

  Widget _buildTxCard() {
    final tx = wifi.txLinkSpeed;
    return LiveMetricCard(
      label: 'Send',
      value: tx?.toStringAsFixed(0),
      unit: 'Mbps',
      color: sendScale.colorOf(tx),
      colorForValue: sendScale.colorOf,
      history: history.txSpeed,
      buildExplanation: () => sendExplanation(tx, rssi: wifi.rssi),
    );
  }

  Widget _buildStabilityCard() {
    final score = history.stability.last;
    if (score == null) {
      return _StabilityCollectingCard(ticks: history.stability.length);
    }
    return LiveMetricCard(
      label: 'Stability',
      value: score.toStringAsFixed(0),
      unit: '/100',
      color: stabilityScale.colorOf(score),
      colorForValue: stabilityScale.colorOf,
      history: history.stability,
      buildExplanation: () => stabilityExplanation(
        score,
        rssi: _signalKnown ? wifi.rssi : null,
        latency: ping.averageLatency,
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
        ? 'Measuring...'
        : 'Measuring $dots of 3';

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
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'STABILITY',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1A1A2E).withValues(alpha: 0.55),
                letterSpacing: 1,
              ),
            ),
          ),
          const SizedBox(height: 5),
          // Hint text — same font size as value area (26px height)
          SizedBox(
            height: 26,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                hint,
                maxLines: 1,
                softWrap: false,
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
                    'No WiFi',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1A1A2E),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Connect to WiFi and\nyour values show up here.',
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
      title: 'Frequency band',
      subtitle: band,
      subtitleColor: const Color(0xFF0099FF),
      items: bandExplanation(frequency),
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
            // Diagnostics shows the whole name.
            Flexible(
              child: Text(
                ssid,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: badgeColor,
                ),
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
