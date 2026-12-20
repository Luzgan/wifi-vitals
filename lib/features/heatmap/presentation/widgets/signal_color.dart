import 'package:material_ui/material_ui.dart';
import '../../data/models/heatmap_point.dart';

/// Colors of the survey map: red at -90 dBm, orange at -60, green at -30.
const signalWeak = Color(0xFFFF5252);
const signalMiddle = Color(0xFFFF9100);
const signalStrong = Color(0xFF00C853);

/// Color of a place without a WiFi connection.
const noConnectionColor = Color(0xFF1A1A2E);

/// Readings weaker than this are marked as a dead zone, in dBm.
const deadZoneRssi = -80;

bool isDeadZone(HeatmapPoint point) =>
    !point.connected || point.rssi < deadZoneRssi;

Color signalColor(num rssi) {
  final t = (rssi.clamp(-90, -30) + 90) / 60;
  return t < 0.5
      ? Color.lerp(signalWeak, signalMiddle, t * 2)!
      : Color.lerp(signalMiddle, signalStrong, (t - 0.5) * 2)!;
}

Color pointColor(HeatmapPoint point) =>
    point.connected ? signalColor(point.rssi) : noConnectionColor;

/// Draw one reading as a dot, or as a crossed dot without a connection.
void drawReading(
  Canvas canvas,
  Offset center,
  HeatmapPoint point, {
  double radius = 4,
}) {
  final size = point.connected ? radius : radius + 2;
  canvas.drawCircle(center, size, Paint()..color = pointColor(point));
  canvas.drawCircle(
    center,
    size,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.35,
  );
  if (point.connected) return;

  final cross = Paint()
    ..color = Colors.white
    ..strokeWidth = radius * 0.35
    ..strokeCap = StrokeCap.round;
  final arm = radius * 0.6;
  canvas.drawLine(
      center - Offset(arm, arm), center + Offset(arm, arm), cross);
  canvas.drawLine(
      center - Offset(arm, -arm), center + Offset(arm, -arm), cross);
}
