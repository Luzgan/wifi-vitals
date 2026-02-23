class HeatmapPoint {
  final int? id;
  final String sessionId;
  final double x;
  final double y;
  final int floor;
  final int rssi;
  final String ssid;
  final String bssid;
  final int frequency;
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
    required this.ssid,
    required this.bssid,
    required this.frequency,
    this.latency,
    this.packetLoss,
    this.jitter,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'x': x,
        'y': y,
        'floor': floor,
        'rssi': rssi,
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
