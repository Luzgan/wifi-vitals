import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/models/ping_result.dart';
import '../../../data/services/wifi_info_service.dart';
import '../../../core/utils/signal_utils.dart';
import '../providers/dashboard_providers.dart';
import '../providers/metric_history.dart';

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
          // Signal hero — hide when signal data is unavailable
          // (iOS with signalStrength=0 returns rssi=-100 estimated)
          if (!(wifi.rssiEstimated && wifi.rssi <= -100))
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
                    color: _latencyColor(ping.averageLatency),
                    colorForValue: _latencyColor,
                    history: history.latency,
                    buildExplanation: () =>
                        _latencyExplanation(ping.averageLatency),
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
                    color: _jitterColor(ping.jitter),
                    colorForValue: _jitterColor,
                    history: history.jitter,
                    buildExplanation: () => _jitterExplanation(ping.jitter),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LiveMetricCard(
                    label: 'Packet loss',
                    value: packetLoss?.toStringAsFixed(0),
                    unit: '%',
                    color: _packetLossColor(packetLoss),
                    colorForValue: _packetLossColor,
                    history: history.packetLoss,
                    buildExplanation: () => _packetLossExplanation(packetLoss),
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
      color: _linkSpeedColor(rx),
      colorForValue: _linkSpeedColor,
      history: history.rxSpeed,
      buildExplanation: () => _rxExplanation(rx),
    );
  }

  Widget _buildTxCard() {
    final tx = wifi.txLinkSpeed;
    return LiveMetricCard(
      label: 'Send',
      value: tx?.toStringAsFixed(0),
      unit: 'Mbps',
      color: _linkSpeedColor(tx),
      colorForValue: _linkSpeedColor,
      history: history.txSpeed,
      buildExplanation: () => _txExplanation(tx),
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
      color: _stabilityColor(score),
      colorForValue: _stabilityColor,
      history: history.stability,
      buildExplanation: () => _stabilityExplanation(
        score,
        rssi: wifi.rssi,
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

// ── Color functions ──

const _noValueColor = Color(0xFFBDBDBD);

Color _latencyColor(double? latency) {
  if (latency == null) return _noValueColor;
  if (latency < 20) return const Color(0xFF00C853);
  if (latency < 50) return const Color(0xFF64DD17);
  if (latency < 100) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _jitterColor(double? jitter) {
  if (jitter == null) return _noValueColor;
  if (jitter < 5) return const Color(0xFF00C853);
  if (jitter < 15) return const Color(0xFF64DD17);
  if (jitter < 30) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _linkSpeedColor(double? speed) {
  if (speed == null) return _noValueColor;
  if (speed >= 300) return const Color(0xFF00C853);
  if (speed >= 100) return const Color(0xFF64DD17);
  if (speed >= 50) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _packetLossColor(double? loss) {
  if (loss == null) return _noValueColor;
  if (loss <= 0) return const Color(0xFF00C853);
  if (loss < 2) return const Color(0xFF64DD17);
  if (loss < 5) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

Color _stabilityColor(double? score) {
  if (score == null) return _noValueColor;
  if (score >= 80) return const Color(0xFF00C853);
  if (score >= 60) return const Color(0xFF64DD17);
  if (score >= 40) return const Color(0xFFFF9100);
  return const Color(0xFFFF5252);
}

// ── Explanation functions ──

/// A sentence that begins with the measured value: "At 23 ms, ...".
ExplanationText _at(String value, String rest) =>
    richLine([plain('At '), highlight(value), plain(', $rest')]);

ExplanationText _line(String text) => richLine([plain(text)]);

List<ExplanationItem> _latencyExplanation(double? latency) {
  final items = <ExplanationItem>[
    _line('Latency is the time a message takes to a server and back. '
        'Lower is better.'),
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
    items.add(_at(
      '${latency.toStringAsFixed(0)} ms',
      switch (latency) {
        < 20 => 'games and video calls react right away.',
        < 50 => 'video calls and games run smoothly.',
        < 100 => 'browsing and streaming are fine. In video calls you may '
            'notice a short delay.',
        _ => 'you\'ll notice delays in calls and while pages load. Move '
            'closer to the router and see if it gets better.',
      },
    ));
  }
  return items;
}

List<ExplanationItem> _jitterExplanation(double? jitter) {
  final items = <ExplanationItem>[
    _line('Jitter shows how much the latency jumps up and down. Lower is '
        'better.'),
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
    items.add(_at(
      '${jitter.toStringAsFixed(1)} ms',
      switch (jitter) {
        < 5 => 'the sound in calls stays clear.',
        < 15 => 'you may hear a short stutter in a call now and then.',
        < 30 => 'the sound in video calls can get choppy.',
        _ => 'calls get choppy and videos pause to load. Often the reason is '
            'other WiFi networks nearby, or many devices on yours.',
      },
    ));
  }
  return items;
}

List<ExplanationItem> _rxExplanation(double? rx) {
  final items = <ExplanationItem>[
    _line('This is the top speed at which your phone can receive data from '
        'the router right now.'),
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
    items.add(richLine([
      plain('Usually 50 to 70% of it arrives. With '),
      highlight('${rx.toStringAsFixed(0)} Mbps'),
      plain(' that\'s about '),
      highlight('${(rx * 0.6).toStringAsFixed(0)} Mbps'),
      plain('. '),
      plain(switch (rx) {
        >= 300 => 'That\'s plenty for 4K videos and large downloads.',
        >= 100 => 'That\'s enough for HD videos and most downloads.',
        >= 50 => 'Videos play, but 4K and large downloads can be slow.',
        _ => 'That\'s slow. Move closer to the router or switch to 5 GHz.',
      }),
    ]));
  }
  return items;
}

List<ExplanationItem> _txExplanation(double? tx) {
  final items = <ExplanationItem>[
    _line('This is the top speed at which your phone can send data to the '
        'router right now. It\'s often lower than receiving, because a phone '
        'sends with less power.'),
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
    items.add(_at(
      '${tx.toStringAsFixed(0)} Mbps',
      switch (tx) {
        >= 100 => 'photos and backups upload quickly.',
        >= 50 => 'video calls and most uploads run fine.',
        _ => 'uploads are slow and others may see you blurry in video calls.',
      },
    ));
  }
  return items;
}

List<ExplanationItem> _packetLossExplanation(double? packetLoss) {
  final items = <ExplanationItem>[
    _line('The app keeps sending tiny test messages. This is how many of the '
        'last 100 got no answer. You notice even a few percent.'),
  ];
  if (packetLoss == null) {
    items.add(_line('You\'ll see a value after 25 of them, in about half a minute.'));
    return items;
  }
  items.add(ExplanationGauge(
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
  ));
  items.add(packetLoss <= 0
      ? _line('Every one of them got an answer.')
      : _at(
          '${packetLoss.toStringAsFixed(0)}%',
          switch (packetLoss) {
            < 2 => 'you\'ll hardly notice it.',
            < 5 => 'video calls and games can stutter.',
            _ => 'calls stutter and downloads can fail. Move closer to the '
                'router or restart it.',
          },
        ));
  return items;
}

List<ExplanationItem> _stabilityExplanation(double? score,
    {int? rssi, double? latency}) {
  final items = <ExplanationItem>[
    _line('Stability shows how steady your signal and your latency are. When '
        'they keep jumping, calls drop and videos pause to load.'),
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
    items.add(_at(
      '${score.toStringAsFixed(0)}/100',
      switch (score) {
        >= 80 => 'your connection is steady.',
        >= 60 => 'your connection is mostly steady, with a jump now and then.',
        >= 40 => 'your signal or your latency keeps jumping. A place with '
            'fewer walls to the router may help.',
        _ => 'your connection keeps changing. That happens while you walk '
            'around, near a running microwave, or with many devices on the '
            'WiFi.',
      },
    ));
    // A steady connection can still be a bad one.
    final isWeakSignal = rssi != null && rssi < -70;
    final isHighLatency = latency != null && latency > 50;
    if (score >= 60 && (isWeakSignal || isHighLatency)) {
      items.add(richLine([
        plain('Your '),
        if (isWeakSignal) ...[
          plain('signal is weak ('),
          highlight('$rssi dBm'),
          plain(')'),
        ],
        if (isWeakSignal && isHighLatency) plain(' and your '),
        if (isHighLatency) ...[
          plain('latency is high ('),
          highlight('${latency.toStringAsFixed(0)} ms'),
          plain(')'),
        ],
        plain('. It hardly changes, so the score is still high.'),
      ]));
    }
  }
  return items;
}

List<ExplanationItem> _bandExplanation(int? frequency) =>
    switch (frequency == null ? null : frequencyToBand(frequency)) {
      '2.4 GHz' => [
          _line('2.4 GHz reaches far and gets through walls best. It\'s also '
              'the slowest, and your neighbors\' networks often crowd it.'),
          _line('Good for rooms far from the router.'),
        ],
      '5 GHz' => [
          _line('5 GHz is faster than 2.4 GHz and less crowded, but walls '
              'weaken it more.'),
          _line('Good for videos and games near the router.'),
        ],
      '6 GHz' => [
          _line('6 GHz is the newest and fastest, and hardly any other '
              'network uses it. It has the shortest reach.'),
          _line('Good in the same room as the router.'),
        ],
      _ => [_line('Your phone doesn\'t say which band the WiFi uses.')],
    };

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
