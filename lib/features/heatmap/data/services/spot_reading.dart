import '../../../../data/models/wifi_info.dart';
import '../models/heatmap_point.dart';

/// How long a place is measured, and what comes out of it.
///
/// Android refreshes the signal about every 3 seconds. What it reports right
/// after the tap can still belong to the place before. So the first 3 seconds
/// are only waited for, and the 3 seconds after that are averaged.
class SpotReading {
  static const interval = Duration(milliseconds: 500);
  static const wait = Duration(seconds: 3);
  static const total = Duration(seconds: 6);

  const SpotReading._();

  /// Turn the readings taken at one place into a point.
  ///
  /// A null reading means the phone had no WiFi connection. When that is so
  /// for more than half of them, the place has none.
  static HeatmapPoint average(
    List<WifiInfo?> readings, {
    required String sessionId,
    required int floor,
    required double x,
    required double y,
    required DateTime timestamp,
  }) {
    final connected = readings.whereType<WifiInfo>().toList();
    if (connected.isEmpty || connected.length * 2 < readings.length) {
      return HeatmapPoint.noConnection(
        sessionId: sessionId,
        floor: floor,
        x: x,
        y: y,
        timestamp: timestamp,
      );
    }
    final sum = connected.fold(0, (sum, wifi) => sum + wifi.rssi);
    final last = connected.last;
    return HeatmapPoint(
      sessionId: sessionId,
      floor: floor,
      x: x,
      y: y,
      rssi: (sum / connected.length).round(),
      ssid: last.ssid,
      bssid: last.bssid,
      frequency: last.frequency ?? 0,
      timestamp: timestamp,
    );
  }
}
