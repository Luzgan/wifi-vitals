import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../../../core/utils/signal_utils.dart';
import '../../../data/services/dns_service.dart';

final dnsServiceProvider = Provider((ref) => DnsService());

final dnsResultsProvider = FutureProvider<List<DnsResult>>((ref) async {
  final service = ref.watch(dnsServiceProvider);
  return service.measureMultipleDns();
});

class DiagnosticsScreen extends ConsumerWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wifiAsync = ref.watch(liveWifiInfoProvider);
    final pingAsync = ref.watch(livePingProvider);
    final dnsAsync = ref.watch(dnsResultsProvider);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
        const Text(
          'Diagnostics',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: Color(0xFF1A1A2E),
          ),
        ),
        const SizedBox(height: 16),

        // Network Details
        _DiagCard(
          title: 'Network Details',
          children: wifiAsync.when(
            data: (wifi) => [
              _DiagRow('SSID', wifi?.ssid ?? '--'),
              _DiagRow('BSSID', wifi?.bssid ?? '--'),
              _DiagRow('Security', wifi?.security ?? '--'),
              _DiagRow('Link Speed', wifi?.linkSpeed != null ? '${wifi!.linkSpeed!.toStringAsFixed(0)} Mbps' : '--'),
              _DiagRow('IP Address', wifi?.ipAddress ?? '--'),
            ],
            loading: () => [const _DiagRow('Loading...', '')],
            error: (_, _) => [const _DiagRow('Error', 'Could not load')],
          ),
        ),
        const SizedBox(height: 12),

        // Channel Info (Android only — iOS has no frequency/channel APIs)
        if (PlatformCapabilities.hasFrequencyInfo) ...[
          _DiagCard(
            title: 'Channel Info',
            children: wifiAsync.when(
              data: (wifi) {
                final congestion = ref.watch(channelCongestionProvider);
                return [
                  _DiagRow('Channel', wifi?.channel?.toString() ?? '--'),
                  _DiagRow('Frequency', wifi?.frequency != null ? '${wifi!.frequency} MHz' : '--'),
                  _DiagRow('Band', wifi?.frequency != null ? frequencyToBand(wifi!.frequency!) : '--'),
                  congestion.when(
                    data: (count) => _DiagRowWithStatus(
                      'Congestion',
                      count != null ? '$count network${count == 1 ? '' : 's'}' : '--',
                      count == null ? _Status.good : count <= 1 ? _Status.good : count <= 3 ? _Status.warn : _Status.bad,
                    ),
                    loading: () => const _DiagRow('Congestion', 'Scanning...'),
                    error: (_, _) => const _DiagRow('Congestion', '--'),
                  ),
                ];
              },
              loading: () => [const _DiagRow('Loading...', '')],
              error: (_, _) => [const _DiagRow('Error', '')],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Connection Quality
        _DiagCard(
          title: 'Connection Quality',
          children: pingAsync.when(
            data: (ping) => [
              _DiagRowWithStatus(
                'Packet Loss',
                '${ping.packetLoss.toStringAsFixed(1)}%',
                ping.packetLoss < 1 ? _Status.good : ping.packetLoss < 5 ? _Status.warn : _Status.bad,
              ),
              _DiagRowWithStatus(
                'Jitter',
                ping.jitter != null ? '${ping.jitter!.toStringAsFixed(1)} ms' : '--',
                ping.jitter != null && ping.jitter! < 5 ? _Status.good : ping.jitter != null && ping.jitter! < 20 ? _Status.warn : _Status.bad,
              ),
              _DiagRowWithStatus(
                'Latency',
                ping.averageLatency != null ? '${ping.averageLatency!.toStringAsFixed(0)} ms' : '--',
                ping.averageLatency != null && ping.averageLatency! < 50 ? _Status.good : ping.averageLatency != null && ping.averageLatency! < 100 ? _Status.warn : _Status.bad,
              ),
            ],
            loading: () => [const _DiagRow('Measuring...', '')],
            error: (_, _) => [const _DiagRow('Error', '')],
          ),
        ),
        const SizedBox(height: 12),

        // DNS Resolution
        _DiagCard(
          title: 'DNS Resolution',
          children: dnsAsync.when(
            data: (results) => results.map((r) => _DnsBar(result: r)).toList(),
            loading: () => [
              const Padding(
                padding: EdgeInsets.all(8),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            ],
            error: (_, _) => [const _DiagRow('Error', 'Could not measure DNS')],
          ),
        ),
      ],
    ),
      ),
    );
  }
}

class _DiagCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _DiagCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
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
          Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1A1A2E).withValues(alpha:0.55),
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _DiagRow extends StatelessWidget {
  final String label;
  final String value;
  const _DiagRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0x0F000000))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: const Color(0xFF1A1A2E).withValues(alpha:0.55),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1A2E),
            ),
          ),
        ],
      ),
    );
  }
}

enum _Status { good, warn, bad }

class _DiagRowWithStatus extends StatelessWidget {
  final String label;
  final String value;
  final _Status status;
  const _DiagRowWithStatus(this.label, this.value, this.status);

  Color get _color => switch (status) {
        _Status.good => const Color(0xFF00C853),
        _Status.warn => const Color(0xFFFF9100),
        _Status.bad => const Color(0xFFFF5252),
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0x0F000000))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: const Color(0xFF1A1A2E).withValues(alpha:0.55),
            ),
          ),
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(shape: BoxShape.circle, color: _color),
              ),
              const SizedBox(width: 6),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1A2E),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DnsBar extends StatelessWidget {
  final DnsResult result;
  const _DnsBar({required this.result});

  Color get _color {
    if (result.resolutionTimeMs < 30) return const Color(0xFF00C853);
    if (result.resolutionTimeMs < 80) return const Color(0xFF0099FF);
    return const Color(0xFF7C4DFF);
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = 100.0;
    final width = (result.resolutionTimeMs / maxMs).clamp(0.05, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: Text(
              result.hostname.replaceAll('.com', ''),
              style: TextStyle(
                fontSize: 12,
                color: const Color(0xFF1A1A2E).withValues(alpha:0.55),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Container(
                height: 6,
                color: const Color(0xFFF5F5F7),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: width,
                  child: Container(
                    decoration: BoxDecoration(
                      color: _color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 46,
            child: Text(
              '${result.resolutionTimeMs.toStringAsFixed(0)}ms',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
