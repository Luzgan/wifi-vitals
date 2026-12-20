import 'package:permission_handler/permission_handler.dart';
import '../models/wifi_info.dart';
import '../../platform/wifi_platform_channel.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../core/utils/signal_utils.dart';

class WifiInfoService {
  final WifiPlatformChannel _channel;

  WifiInfoService({WifiPlatformChannel? channel})
      : _channel = channel ?? WifiPlatformChannel();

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
      ssid: raw['ssid'] as String? ?? 'Unknown',
      bssid: raw['bssid'] as String? ?? 'Unknown',
      rssi: raw['rssi'] as int? ?? -100,
      rssiEstimated: raw['rssiEstimated'] as bool? ?? false,
      frequency: frequency,
      channel: raw['channel'] as int? ??
          (frequency != null ? frequencyToChannel(frequency) : null),
      linkSpeed: (raw['linkSpeed'] as num?)?.toDouble(),
      security: raw['security'] as String?,
      networkId: raw['networkId'] as int?,
      txLinkSpeed: (raw['txLinkSpeed'] as num?)?.toDouble(),
      rxLinkSpeed: (raw['rxLinkSpeed'] as num?)?.toDouble(),
      maxTxLinkSpeed: (raw['maxTxLinkSpeed'] as num?)?.toDouble(),
      maxRxLinkSpeed: (raw['maxRxLinkSpeed'] as num?)?.toDouble(),
      wifiStandard: raw['wifiStandard'] as String?,
      ipAddress: raw['ipAddress'] as String?,
      hasInternet: raw['hasInternet'] as bool? ?? true,
    );
  }

  /// Scan nearby WiFi networks and count how many are on the same or
  /// overlapping channel as our current connection.
  ///
  /// For 2.4 GHz, channels overlap (±2 channels share spectrum).
  /// For 5 GHz and 6 GHz, channels do not overlap.
  /// Returns null if scan fails or no WiFi connection.
  Future<int?> getChannelCongestion() async {
    if (!PlatformCapabilities.hasWifiScan) return null;

    // Get current connection info
    final wifi = await getCurrentWifiInfo();
    if (wifi == null || wifi.channel == null || wifi.frequency == null) {
      return null;
    }

    final myChannel = wifi.channel!;
    final myFreq = wifi.frequency!;
    final myBssid = wifi.bssid;

    // Scan nearby networks
    final networks = await _channel.scanWifiNetworks();
    if (networks == null) return null;

    int count = 0;
    final is24Ghz = myFreq >= 2400 && myFreq <= 2500;

    for (final net in networks) {
      final bssid = net['bssid'] as String?;
      // Skip our own network
      if (bssid == myBssid) continue;

      final channel = net['channel'] as int? ?? -1;
      if (channel < 0) continue;

      if (is24Ghz) {
        // 2.4 GHz: channels within ±2 overlap (20 MHz width = 4 channels)
        if ((channel - myChannel).abs() <= 2) count++;
      } else {
        // 5 GHz / 6 GHz: only exact same channel overlaps
        if (channel == myChannel) count++;
      }
    }
    return count;
  }
}
