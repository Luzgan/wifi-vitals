/// The signal measured at one place.
class HeatmapPoint {
  /// Signal value stored for a place without a WiFi connection.
  static const noConnectionRssi = -100;

  final int? id;
  final String sessionId;

  /// Place on the plan in meters, x to the right and y upwards.
  final double x;
  final double y;

  /// Level of the floor.
  final int floor;
  final int rssi;

  /// False when the phone had no WiFi connection at this place.
  final bool connected;
  final String ssid;
  final String bssid;
  final int frequency;

  // Surveys recorded before version 1.1 also measured pings.
  final double? latency;
  final double? packetLoss;
  final double? jitter;
  final DateTime timestamp;

  const HeatmapPoint({
    this.id,
    required this.sessionId,
    required this.x,
    required this.y,
    this.floor = 0,
    required this.rssi,
    this.connected = true,
    required this.ssid,
    required this.bssid,
    required this.frequency,
    this.latency,
    this.packetLoss,
    this.jitter,
    required this.timestamp,
  });

  /// A place where the phone had no WiFi connection.
  const HeatmapPoint.noConnection({
    this.id,
    required this.sessionId,
    required this.x,
    required this.y,
    this.floor = 0,
    required this.timestamp,
  })  : rssi = noConnectionRssi,
        connected = false,
        ssid = '',
        bssid = '',
        frequency = 0,
        latency = null,
        packetLoss = null,
        jitter = null;

  HeatmapPoint copyWith({int? id, double? x, double? y, int? floor}) {
    return HeatmapPoint(
      id: id ?? this.id,
      sessionId: sessionId,
      x: x ?? this.x,
      y: y ?? this.y,
      floor: floor ?? this.floor,
      rssi: rssi,
      connected: connected,
      ssid: ssid,
      bssid: bssid,
      frequency: frequency,
      latency: latency,
      packetLoss: packetLoss,
      jitter: jitter,
      timestamp: timestamp,
    );
  }

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'x': x,
        'y': y,
        'floor': floor,
        'rssi': rssi,
        'connected': connected ? 1 : 0,
        'ssid': ssid,
        'bssid': bssid,
        'frequency': frequency,
        'latency': latency,
        'packetLoss': packetLoss,
        'jitter': jitter,
        'timestamp': timestamp.toIso8601String(),
      };

  factory HeatmapPoint.fromMap(Map<String, dynamic> map) {
    return HeatmapPoint(
      id: map['id'] as int?,
      sessionId: map['sessionId'] as String,
      x: (map['x'] as num).toDouble(),
      y: (map['y'] as num).toDouble(),
      floor: map['floor'] as int? ?? 0,
      rssi: map['rssi'] as int,
      connected: (map['connected'] as int? ?? 1) != 0,
      ssid: map['ssid'] as String? ?? '',
      bssid: map['bssid'] as String? ?? '',
      frequency: map['frequency'] as int? ?? 0,
      latency: (map['latency'] as num?)?.toDouble(),
      packetLoss: (map['packetLoss'] as num?)?.toDouble(),
      jitter: (map['jitter'] as num?)?.toDouble(),
      timestamp: DateTime.parse(map['timestamp'] as String),
    );
  }
}
