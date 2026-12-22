import 'package:permission_handler/permission_handler.dart';
import '../models/wifi_info.dart';
import '../../platform/wifi_platform_channel.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../core/utils/signal_utils.dart';
import '../../core/utils/wifi_utils.dart';

class WifiInfoService {
  /// Network name when the phone does not tell the real one.
  static const unknownSsid = 'Unknown';

  final WifiPlatformChannel _channel;

  /// Whether nearby networks can be listed.
  final bool hasScan;

  WifiInfoService({WifiPlatformChannel? channel, bool? hasScan})
      : _channel = channel ?? WifiPlatformChannel(),
        hasScan = hasScan ?? PlatformCapabilities.hasWifiScan;

  /// Request location permission (call once, e.g. on startup).
  /// Do NOT call from a polling loop — the system dialog blocks the
  /// iOS main thread run loop, which freezes all Dart timers.
  Future<bool> requestPermissions() async {
    var status = await Permission.location.status;
    if (status.isGranted) return true;
    status = await Permission.location.request();
    return status.isGranted;
  }

  Future<WifiInfo?> getCurrentWifiInfo() async {
    // Don't check permissions here — just try the call.
    // Permission is requested once at startup in app.dart.
    // Checking status can also block on iOS if the permission dialog
    // is active on the main thread.
    final raw = await _channel.getWifiInfo();
    if (raw == null) return null;

    final frequency = raw['frequency'] as int?;

    return WifiInfo(
      ssid: raw['ssid'] as String? ?? unknownSsid,
      bssid: raw['bssid'] as String? ?? 'Unknown',
      rssi: raw['rssi'] as int? ?? -100,
      rssiEstimated: raw['rssiEstimated'] as bool? ?? false,
      frequency: frequency,
      channel: frequency != null ? frequencyToChannel(frequency) : null,
      linkSpeed: _speed(raw['linkSpeed']),
      security: raw['security'] as String? ??
          securityName(raw['capabilities'] as String?),
      networkId: raw['networkId'] as int?,
      txLinkSpeed: _speed(raw['txLinkSpeed']),
      rxLinkSpeed: _speed(raw['rxLinkSpeed']),
      maxTxLinkSpeed: _speed(raw['maxTxLinkSpeed']),
      maxRxLinkSpeed: _speed(raw['maxRxLinkSpeed']),
      wifiStandard:
          wifiStandardName(raw['wifiStandard'] as int?, frequency: frequency),
      ipAddress: raw['ipAddress'] as String?,
      hasInternet: raw['hasInternet'] as bool? ?? true,
      inUse: raw['inUse'] as bool? ?? true,
    );
  }

  /// Speed in Mbps. Android reports -1 when it does not know it.
  static double? _speed(Object? raw) {
    final speed = (raw as num?)?.toDouble();
    return speed == null || speed <= 0 ? null : speed;
  }

  /// Count the nearby networks that share our channel or overlap with it.
  ///
  /// Null when it is not known: without a WiFi connection, or without access
  /// to the location, which Android requires for a scan.
  Future<int?> getChannelCongestion() async {
    if (!hasScan) return null;
    final wifi = await getCurrentWifiInfo();
    final frequency = wifi?.frequency;
    if (wifi == null || frequency == null) return null;

    final networks = await _channel.scanWifiNetworks();
    // A scan always finds at least our own network. An empty list means that
    // Android is not telling.
    if (networks == null || networks.isEmpty) return null;

    return networks
        .where((net) => net['bssid'] != wifi.bssid)
        .where((net) =>
            channelsOverlap(net['frequency'] as int? ?? 0, frequency))
        .length;
  }
}
