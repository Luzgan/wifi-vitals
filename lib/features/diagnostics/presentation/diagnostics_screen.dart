import 'dart:math' as math;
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
          title: 'Network',
          children: tick == null
              ? const [_DiagRow('Loading...', '')]
              : [
                  _DiagRow(
                    'Name',
                    wifi == null
                        ? '--'
                        : wifi.ssid == WifiInfoService.unknownSsid
                            ? 'Hidden by Android'
                            : wifi.ssid,
                  ),
                  _DiagRow('Access point', wifi?.bssid ?? '--'),
                  _DiagRow('Security', wifi?.security ?? '--'),
                  if (PlatformCapabilities.hasWifiStandard)
                    _DiagRow('WiFi standard', wifi?.wifiStandard ?? '--'),
                  _DiagRow('Link speed', _withUnit(wifi?.linkSpeed, 'Mbps')),
                  _DiagRow('IP address', wifi?.ipAddress ?? '--'),
                ],
        ),
        const SizedBox(height: 12),

        // Channel Info (Android only — iOS has no frequency/channel APIs)
        if (PlatformCapabilities.hasFrequencyInfo) ...[
          _DiagCard(
            title: 'Channel',
            children: tick == null
                ? const [_DiagRow('Loading...', '')]
                : [
                    _DiagRow('Number', wifi?.channel?.toString() ?? '--'),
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
                      data: (count) => _DiagRow(
                        'Others on it',
                        count == null
                            ? '--'
                            : '$count network${count == 1 ? '' : 's'}',
                        _status(count?.toDouble(), good: 2, warn: 4),
                      ),
                      loading: () => const _DiagRow('Others on it', 'Searching...'),
                      error: (_, _) => const _DiagRow('Others on it', '--'),
                    ),
                  ],
          ),
          const SizedBox(height: 12),
        ],

        // Connection Quality
        _DiagCard(
          title: 'Connection',
          children: tick == null
              ? const [_DiagRow('Measuring...', '')]
              : [
                  _DiagRow(
                    'Packet loss',
                    packetLoss == null
                        ? '--'
                        : '${packetLoss.toStringAsFixed(1)}%',
                    _status(packetLoss, good: 1, warn: 5),
                  ),
                  _DiagRow(
                    'Jitter',
                    _withUnit(ping?.jitter, 'ms', digits: 1),
                    _status(ping?.jitter, good: 5, warn: 20),
                  ),
                  _DiagRow(
                    'Latency',
                    _withUnit(ping?.averageLatency, 'ms'),
                    _status(ping?.averageLatency, good: 50, warn: 100),
                  ),
                ],
        ),
        const SizedBox(height: 12),

        // DNS Resolution
        _DiagCard(
          title: 'DNS lookup',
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
                'How long it takes to find the address of a website. Your '
                'phone remembers addresses for a while, so measuring again '
                'can be faster.',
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
            error: (_, _) => [const _DiagRow('Couldn\'t look up any address', '')],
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
            height: action == null
                ? null
                : math.max(28, MediaQuery.textScalerOf(context).scale(12) * 1.5),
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

  /// Shown as a dot in front of the value.
  final _Status? status;
  const _DiagRow(this.label, this.value, [this.status]);

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0x0F000000))),
      ),
      // A value that does not fit next to its label goes below it.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 2,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: const Color(0xFF1A1A2E).withValues(alpha: 0.55),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (status != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle, color: status.color),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1A2E),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _Status {
  good(Color(0xFF00C853)),
  warn(Color(0xFFFF9100)),
  bad(Color(0xFFFF5252)),
  unknown(Color(0xFFBDBDBD));

  final Color color;
  const _Status(this.color);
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
    final scaler = MediaQuery.textScalerOf(context);
    final time = result.resolutionTimeMs;
    const maxMs = 100.0;
    final width = time == null ? 0.0 : (time / maxMs).clamp(0.05, 1.0);

    Widget text(String text, double width, Color color, FontWeight weight,
            Alignment alignment) =>
        SizedBox(
          width: width,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: alignment,
            child: Text(
              text,
              style: TextStyle(fontSize: 12, fontWeight: weight, color: color),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: LayoutBuilder(
        builder: (context, space) => Row(
          children: [
            text(
              result.hostname.replaceAll('.com', ''),
              math.min(scaler.scale(76), space.maxWidth * 0.4),
              const Color(0xFF1A1A2E).withValues(alpha: 0.55),
              FontWeight.w400,
              Alignment.centerLeft,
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
            text(
              time == null ? 'failed' : '${time.toStringAsFixed(0)} ms',
              math.min(scaler.scale(46), space.maxWidth * 0.3),
              _color,
              FontWeight.w700,
              Alignment.centerRight,
            ),
          ],
        ),
      ),
    );
  }
}
