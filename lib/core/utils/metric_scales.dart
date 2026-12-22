import 'package:material_ui/material_ui.dart';

const _green = Color(0xFF00C853);
const _lightGreen = Color(0xFF64DD17);
const _orange = Color(0xFFFF9100);
const _red = Color(0xFFFF5252);
const _darkRed = Color(0xFFD50000);

const noValueColor = Color(0xFFBDBDBD);

/// "34 ms", but "7%" and "92/100".
String withUnit(String value, String unit) =>
    unit == '%' || unit.startsWith('/') ? '$value$unit' : '$value $unit';

/// The values from [start] up to [end], with their color and a word for them.
class ScaleZone {
  final double start;
  final double end;
  final Color color;
  final String label;
  const ScaleZone(this.start, this.end, this.color, this.label);
}

/// How good a value is. Cards, popups and Diagnostics all use these scales.
class MetricScale {
  final String unit;

  /// From the lowest values to the highest.
  final List<ScaleZone> zones;
  const MetricScale(this.unit, this.zones);

  /// Values outside of the scale belong to its first or last zone.
  ScaleZone zoneOf(double value) =>
      zones.lastWhere((zone) => value >= zone.start, orElse: () => zones.first);

  Color colorOf(double? value) =>
      value == null ? noValueColor : zoneOf(value).color;

  /// The place of a value on the scale, from 0 to 1. All zones are equally
  /// wide there, so that every label has room.
  double positionOf(double value) {
    final zone = zoneOf(value);
    final inZone = (value - zone.start) / (zone.end - zone.start);
    return (zones.indexOf(zone) + inZone.clamp(0.0, 1.0)) / zones.length;
  }
}

const signalScale = MetricScale('dBm', [
  ScaleZone(-90, -80, _darkRed, 'Very weak'),
  ScaleZone(-80, -70, _red, 'Poor'),
  ScaleZone(-70, -60, _orange, 'Fair'),
  ScaleZone(-60, -50, _lightGreen, 'Good'),
  ScaleZone(-50, -30, _green, 'Excellent'),
]);

const latencyScale = MetricScale('ms', [
  ScaleZone(0, 20, _green, 'Excellent'),
  ScaleZone(20, 50, _lightGreen, 'Good'),
  ScaleZone(50, 100, _orange, 'Fair'),
  ScaleZone(100, 200, _red, 'Poor'),
]);

const jitterScale = MetricScale('ms', [
  ScaleZone(0, 5, _green, 'Excellent'),
  ScaleZone(5, 15, _lightGreen, 'Good'),
  ScaleZone(15, 30, _orange, 'Fair'),
  ScaleZone(30, 60, _red, 'Poor'),
]);

const packetLossScale = MetricScale('%', [
  ScaleZone(0, 0.5, _green, 'Excellent'),
  ScaleZone(0.5, 2, _lightGreen, 'Good'),
  ScaleZone(2, 5, _orange, 'Fair'),
  ScaleZone(5, 10, _red, 'Poor'),
]);

const receiveScale = MetricScale('Mbps', [
  ScaleZone(0, 50, _red, 'Poor'),
  ScaleZone(50, 100, _orange, 'Fair'),
  ScaleZone(100, 300, _lightGreen, 'Good'),
  ScaleZone(300, 600, _green, 'Excellent'),
]);

const sendScale = MetricScale('Mbps', [
  ScaleZone(0, 25, _red, 'Poor'),
  ScaleZone(25, 50, _orange, 'Fair'),
  ScaleZone(50, 100, _lightGreen, 'Good'),
  ScaleZone(100, 400, _green, 'Excellent'),
]);

const stabilityScale = MetricScale('/100', [
  ScaleZone(0, 40, _red, 'Very jumpy'),
  ScaleZone(40, 60, _orange, 'Jumpy'),
  ScaleZone(60, 80, _lightGreen, 'Mostly steady'),
  ScaleZone(80, 100, _green, 'Steady'),
]);
