import 'package:material_ui/material_ui.dart';

enum SignalQuality { excellent, good, fair, poor, veryWeak }

SignalQuality rssiToQuality(int rssi) {
  if (rssi >= -50) return SignalQuality.excellent;
  if (rssi >= -60) return SignalQuality.good;
  if (rssi >= -70) return SignalQuality.fair;
  if (rssi >= -80) return SignalQuality.poor;
  return SignalQuality.veryWeak;
}

double rssiToPercentage(int rssi) {
  final clamped = rssi.clamp(-100, -30);
  return ((clamped + 100) / 70.0 * 100).clamp(0, 100);
}

Color qualityColor(SignalQuality quality) {
  switch (quality) {
    case SignalQuality.excellent:
      return const Color(0xFF00C853);
    case SignalQuality.good:
      return const Color(0xFF64DD17);
    case SignalQuality.fair:
      return const Color(0xFFFF9100);
    case SignalQuality.poor:
      return const Color(0xFFFF5252);
    case SignalQuality.veryWeak:
      return const Color(0xFFD50000);
  }
}

String qualityLabel(SignalQuality quality) {
  switch (quality) {
    case SignalQuality.excellent:
      return 'Excellent';
    case SignalQuality.good:
      return 'Good';
    case SignalQuality.fair:
      return 'Fair';
    case SignalQuality.poor:
      return 'Poor';
    case SignalQuality.veryWeak:
      return 'Very weak';
  }
}

String qualityDescription(SignalQuality quality) {
  switch (quality) {
    case SignalQuality.excellent:
      return 'Strong enough for everything';
    case SignalQuality.good:
      return 'Good for videos and calls';
    case SignalQuality.fair:
      return 'Videos and calls can stutter';
    case SignalQuality.poor:
      return 'Videos and calls will often stutter';
    case SignalQuality.veryWeak:
      return 'Almost out of range';
  }
}

/// Channel number for a frequency in MHz. Null when it is not a WiFi channel.
int? frequencyToChannel(int freq) {
  if (freq == 2484) return 14;
  if (freq >= 2412 && freq <= 2472) return (freq - 2407) ~/ 5;
  if (freq >= 5160 && freq <= 5895) return (freq - 5000) ~/ 5;
  if (freq == 5935) return 2;
  if (freq >= 5955 && freq <= 7115) return (freq - 5950) ~/ 5;
  return null;
}

String frequencyToBand(int freq) {
  if (freq >= 2400 && freq <= 2500) return '2.4 GHz';
  if (freq >= 5100 && freq <= 5900) return '5 GHz';
  if (freq >= 5925 && freq <= 7125) return '6 GHz';
  return 'Unknown';
}
