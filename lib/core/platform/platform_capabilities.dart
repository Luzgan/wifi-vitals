import 'dart:io' show Platform;

/// Centralized platform capability flags.
///
/// Use these instead of scattering `Platform.isIOS` checks throughout the
/// codebase. Each flag documents exactly what is and isn't available on each
/// platform.
class PlatformCapabilities {
  PlatformCapabilities._();

  /// Whether RSSI in dBm is natively available (Android only).
  /// iOS provides a normalized 0-1 signal that we convert to estimated dBm.
  static bool get hasNativeRssi => Platform.isAndroid;

  /// Whether WiFi frequency, channel, and band info is available.
  static bool get hasFrequencyInfo => Platform.isAndroid;

  /// Whether WiFi link speed (Rx/Tx) is available.
  static bool get hasLinkSpeed => Platform.isAndroid;

  /// Whether WiFi network scanning (nearby APs) is available.
  static bool get hasWifiScan => Platform.isAndroid;

  /// Whether detailed WiFi standard info (WiFi 4/5/6/6E/7) is available.
  static bool get hasWifiStandard => Platform.isAndroid;

  /// Whether detailed security type (WPA2/WPA3/OWE) is available.
  /// iOS can only report "Secure" vs "Open".
  static bool get hasSecurityDetail => Platform.isAndroid;

  /// Whether native ICMP ping works. iOS restricts raw sockets.
  static bool get hasIcmpPing => Platform.isAndroid;

  /// Whether multi-floor heatmap support is enabled.
  /// Requires barometer hardware and further testing.
  static const bool enableMultiFloor = false;
}
