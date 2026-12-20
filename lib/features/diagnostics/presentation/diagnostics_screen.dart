import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../dashboard/presentation/widgets/connection_notices.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../../../core/utils/signal_utils.dart';
import '../../../data/services/dns_service.dart';
import '../../../data/services/wifi_info_service.dart';

final dnsServiceProvider = Provider((ref) => DnsService());

/// Measured again every time Diagnostics is opened.
final dnsResultsProvider =
    FutureProvider.autoDispose<List<DnsResult>>((ref) async {
  final service = ref.watch(dnsServiceProvider);
  return service.measureMultipleDns();
});

class DiagnosticsScreen extends ConsumerWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tick = ref.watch(liveTickProvider);
    final wifi = tick?.wifi;
    final ping = tick?.ping;
    final packetLoss = tick?.packetLoss;
    final congestion = ref.watch(channelCongestionProvider);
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

        if (wifi != null) ConnectionNotices(wifi: wifi),

        // Network Details
        _DiagCard(
          title: 'Network Details',
          children: tick == null
              ? const [_DiagRow('Loading...', '')]
              : [
                  _DiagRow(
                    'SSID',
                    wifi == null
                        ? '--'
                        : wifi.ssid == WifiInfoService.unknownSsid
                            ? 'Hidden'
                            : wifi.ssid,
                  ),
                  _DiagRow('BSSID', wifi?.bssid ?? '--'),
                  _DiagRow('Security', wifi?.security ?? '--'),
                  if (PlatformCapabilities.hasWifiStandard)
                    _DiagRow('WiFi Standard', wifi?.wifiStandard ?? '--'),
                  _DiagRow('Link Speed', _withUnit(wifi?.linkSpeed, 'Mbps')),
                  _DiagRow('IP Address', wifi?.ipAddress ?? '--'),
                ],
        ),
        const SizedBox(height: 12),

        // Channel Info (Android only — iOS has no frequency/channel APIs)
        if (PlatformCapabilities.hasFrequencyInfo) ...[
          _DiagCard(
            title: 'Channel Info',
            children: tick == null
                ? const [_DiagRow('Loading...', '')]
                : [
                    _DiagRow('Channel', wifi?.channel?.toString() ?? '--'),
                    _DiagRow(
                        'Frequency',
                        wifi?.frequency != null
                            ? '${wifi!.frequency} MHz'
                            : '--'),
                    _DiagRow(
                        'Band',
                        wifi?.frequency != null
                            ? frequencyToBand(wifi!.frequency!)
                            : '--'),
                    congestion.when(
                      data: (count) => _DiagRowWithStatus(
                        'Congestion',
                        count == null
                            ? '--'
                            : '$count network${count == 1 ? '' : 's'}',
                        _status(count?.toDouble(), good: 2, warn: 4),
                      ),
                      loading: () => const _DiagRow('Congestion', 'Scanning...'),
                      error: (_, _) => const _DiagRow('Congestion', '--'),
                    ),
                  ],
          ),
          const SizedBox(height: 12),
        ],

        // Connection Quality
        _DiagCard(
          title: 'Connection Quality',
          children: tick == null
              ? const [_DiagRow('Measuring...', '')]
              : [
                  _DiagRowWithStatus(
                    'Packet Loss',
                    packetLoss == null
                        ? '--'
                        : '${packetLoss.toStringAsFixed(1)}%',
                    _status(packetLoss, good: 1, warn: 5),
                  ),
                  _DiagRowWithStatus(
                    'Jitter',
                    _withUnit(ping?.jitter, 'ms', digits: 1),
                    _status(ping?.jitter, good: 5, warn: 20),
                  ),
                  _DiagRowWithStatus(
                    'Latency',
                    _withUnit(ping?.averageLatency, 'ms'),
                    _status(ping?.averageLatency, good: 50, warn: 100),
                  ),
                ],
        ),
        const SizedBox(height: 12),

        // DNS Resolution
        _DiagCard(
          title: 'DNS Resolution',
          action: IconButton(
            onPressed: dnsAsync.isLoading
                ? null
                : () => ref.invalidate(dnsResultsProvider),
            tooltip: 'Measure again',
            icon: const Icon(Icons.refresh_rounded, size: 20),
            color: const Color(0xFF0099FF),
          ),
          children: dnsAsync.when(
            skipLoadingOnRefresh: false,
            data: (results) => [
              for (final result in results) _DnsBar(result: result),
              const SizedBox(height: 6),
              Text(
                'The phone remembers addresses for a while. A repeated '
                'lookup can be faster than the DNS server really is.',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
                ),
              ),
            ],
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

String _withUnit(double? value, String unit, {int digits = 0}) =>
    value == null ? '--' : '${value.toStringAsFixed(digits)} $unit';

/// Below [good] is good, below [warn] is a warning, the rest is bad.
_Status _status(double? value, {required double good, required double warn}) {
  if (value == null) return _Status.unknown;
  if (value < good) return _Status.good;
  return value < warn ? _Status.warn : _Status.bad;
}

class _DiagCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  /// A button in the corner.
  final Widget? action;
  const _DiagCard({required this.title, required this.children, this.action});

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
          SizedBox(
            height: action == null ? null : 28,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.55),
                      letterSpacing: 1,
                    ),
                  ),
                ),
                ?action,
              ],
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

enum _Status { good, warn, bad, unknown }

class _DiagRowWithStatus extends StatelessWidget {
  final String label;
  final String value;
  final _Status status;
  const _DiagRowWithStatus(this.label, this.value, this.status);

  Color get _color => switch (status) {
        _Status.good => const Color(0xFF00C853),
        _Status.warn => const Color(0xFFFF9100),
        _Status.bad => const Color(0xFFFF5252),
        _Status.unknown => const Color(0xFFBDBDBD),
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

  Color get _color => switch (result.resolutionTimeMs) {
        null => const Color(0xFFFF5252),
        < 30 => const Color(0xFF00C853),
        < 80 => const Color(0xFF0099FF),
        _ => const Color(0xFF7C4DFF),
      };

  @override
  Widget build(BuildContext context) {
    final time = result.resolutionTimeMs;
    const maxMs = 100.0;
    final width = time == null ? 0.0 : (time / maxMs).clamp(0.05, 1.0);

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
              time == null ? 'failed' : '${time.toStringAsFixed(0)}ms',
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
