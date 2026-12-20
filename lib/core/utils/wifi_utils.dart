/// Plain names for the values that Android reports about a WiFi network.
library;

/// Security from the capabilities in a scan result.
///
/// Examples: `[WPA2-PSK-CCMP-128][RSN-PSK-CCMP-128][ESS]` is WPA2,
/// `[RSN-SAE-CCMP-128][ESS]` is WPA3 and `[ESS]` is open. WPA3 never appears
/// by name: it is recognized by SAE. Null when the capabilities are unknown.
String? securityName(String? capabilities) {
  if (capabilities == null || capabilities.isEmpty) return null;
  bool has(String part) => capabilities.contains(part);

  if (has('OWE')) return 'Enhanced Open';
  if (has('SAE')) return has('PSK') ? 'WPA2/WPA3' : 'WPA3';
  if (has('SUITE_B') || has('SUITE-B')) return 'WPA3';
  if (has('WPA2') || has('RSN')) return 'WPA2';
  if (has('WPA')) return 'WPA';
  if (has('WAPI')) return 'WAPI';
  if (has('WEP')) return 'WEP';
  return 'Open';
}

/// Name of a WiFi standard from Android's number for it.
String? wifiStandardName(int? standard, {int? frequency}) {
  return switch (standard) {
    4 => 'WiFi 4 (802.11n)',
    5 => 'WiFi 5 (802.11ac)',
    6 when frequency != null && frequency >= 5925 => 'WiFi 6E (802.11ax)',
    6 => 'WiFi 6 (802.11ax)',
    7 => 'WiGig (802.11ad)',
    8 => 'WiFi 7 (802.11be)',
    1 => '802.11a/b/g',
    _ => null,
  };
}

/// Whether two networks on these frequencies (MHz) disturb each other.
///
/// Channels in the 2.4 GHz band are up to 22 MHz wide but only 5 MHz apart, so
/// each one overlaps with the four on either side. In the other bands the
/// channels do not overlap.
bool channelsOverlap(int a, int b) {
  bool is24(int f) => f >= 2400 && f <= 2500;
  return is24(a) && is24(b) ? (a - b).abs() < 22 : a == b;
}
