// ignore_for_file: avoid_print
// Generates the WiFi Vitals app icon: a heart with ECG pulse + WiFi arcs.
//
// Usage: dart run tool/generate_icon.dart
//
// Produces:
//   assets/icon/app_icon.png          — 1024×1024 full icon (legacy)
//   assets/icon/app_icon_foreground.png — 1024×1024 foreground for adaptive icon

import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

const size = 1024;
const center = size / 2;

// App gradient colors
const blue = 0xFF0099FF;
const purple = 0xFF7C4DFF;

void main() {
  print('Generating WiFi Vitals icon...');

  final white = img.ColorRgba8(255, 255, 255, 255);

  // --- Full icon (with background) ---
  final icon = img.Image(width: size, height: size);
  img.fill(icon, color: white);
  _drawGradientHeart(icon);
  _drawPulseLine(icon, white, strokeWidth: 26);
  _drawWifiArcs(icon, white, strokeWidth: 22);

  File('assets/icon/app_icon.png').writeAsBytesSync(img.encodePng(icon));
  print('  -> assets/icon/app_icon.png');

  // --- Foreground only (transparent background for adaptive icon) ---
  final fg = img.Image(width: size, height: size);
  _drawGradientHeart(fg);
  _drawPulseLine(fg, white, strokeWidth: 26);
  _drawWifiArcs(fg, white, strokeWidth: 22);

  File('assets/icon/app_icon_foreground.png')
      .writeAsBytesSync(img.encodePng(fg));
  print('  -> assets/icon/app_icon_foreground.png');

  print('Done!');
}

/// Checks if point (px, py) is inside the heart shape.
/// Heart is right-side up: lobes at top, point at bottom.
bool _isInsideHeart(double px, double py) {
  // Normalize to [-1, 1] range
  final x = (px - center) / (size * 0.38);
  // Negate y so the heart points downward (screen coords: y increases down)
  final y = -(py - center * 1.08) / (size * 0.38);

  // Heart equation: (x² + y² - 1)³ - x²y³ ≤ 0
  final x2 = x * x;
  final y2 = y * y;
  final val = math.pow(x2 + y2 - 1, 3) - x2 * y2 * y;
  return val <= 0;
}

/// Lerp between blue and purple based on x position for gradient.
img.Color _gradientColor(double x) {
  final t = (x / size).clamp(0.0, 1.0);

  final r1 = (blue >> 16) & 0xFF;
  final g1 = (blue >> 8) & 0xFF;
  final b1 = blue & 0xFF;

  final r2 = (purple >> 16) & 0xFF;
  final g2 = (purple >> 8) & 0xFF;
  final b2 = purple & 0xFF;

  final r = (r1 + (r2 - r1) * t).round();
  final g = (g1 + (g2 - g1) * t).round();
  final b = (b1 + (b2 - b1) * t).round();

  return img.ColorRgba8(r, g, b, 255);
}

/// Draw a gradient-filled heart on the image.
void _drawGradientHeart(img.Image image) {
  for (var py = 0; py < size; py++) {
    for (var px = 0; px < size; px++) {
      if (_isInsideHeart(px.toDouble(), py.toDouble())) {
        image.setPixel(px, py, _gradientColor(px.toDouble()));
      }
    }
  }
}

/// Draw a thick line segment by stamping circles along its path.
void _drawThickLine(
    img.Image image, double x0, double y0, double x1, double y1,
    img.Color color, double width) {
  final dx = x1 - x0;
  final dy = y1 - y0;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 0.001) return;

  final steps = (len * 2).ceil();
  final halfW = width / 2;

  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final cx = x0 + dx * t;
    final cy = y0 + dy * t;

    for (var oy = -halfW.ceil(); oy <= halfW.ceil(); oy++) {
      for (var ox = -halfW.ceil(); ox <= halfW.ceil(); ox++) {
        final dist = math.sqrt(ox * ox + oy * oy);
        if (dist <= halfW) {
          final px = (cx + ox).round();
          final py = (cy + oy).round();
          if (px >= 0 && px < size && py >= 0 && py < size) {
            image.setPixel(px, py, color);
          }
        }
      }
    }
  }
}

/// Draw an arc (partial circle) with given thickness.
/// Angle 0 = right, π/2 = down, π = left, 3π/2 = up (screen coords).
void _drawArc(img.Image image, double cx, double cy, double radius,
    double startAngle, double endAngle, img.Color color, double width) {
  final halfW = width / 2;
  final circumference = radius * (endAngle - startAngle).abs();
  final steps = (circumference * 2).ceil();

  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final angle = startAngle + (endAngle - startAngle) * t;
    final ax = cx + radius * math.cos(angle);
    final ay = cy + radius * math.sin(angle);

    for (var oy = -halfW.ceil(); oy <= halfW.ceil(); oy++) {
      for (var ox = -halfW.ceil(); ox <= halfW.ceil(); ox++) {
        final dist = math.sqrt(ox * ox + oy * oy);
        if (dist <= halfW) {
          final px = (ax + ox).round();
          final py = (ay + oy).round();
          if (px >= 0 && px < size && py >= 0 && py < size) {
            image.setPixel(px, py, color);
          }
        }
      }
    }
  }
}

/// Draw ECG pulse line across the heart.
void _drawPulseLine(img.Image image, img.Color color,
    {required double strokeWidth}) {
  // Baseline sits at the vertical center of the heart
  final y0 = center * 0.98;
  final leftX = size * 0.15;
  final midX = center * 0.88; // pulse spike shifted left to make room for WiFi arcs
  final rightX = size * 0.58; // ends earlier — WiFi arcs take the right side

  // ECG-style spike: flat — dip — sharp up — sharp down — up — flat
  final points = <List<double>>[
    [leftX, y0],
    [midX - size * 0.14, y0], // flat approach
    [midX - size * 0.09, y0 + size * 0.025], // small dip
    [midX - size * 0.04, y0 - size * 0.17], // sharp spike up
    [midX + size * 0.02, y0 + size * 0.10], // sharp spike down
    [midX + size * 0.07, y0 - size * 0.06], // recovery
    [midX + size * 0.12, y0], // back to baseline
    [rightX, y0], // flat exit
  ];

  for (var i = 0; i < points.length - 1; i++) {
    _drawThickLine(image, points[i][0], points[i][1],
        points[i + 1][0], points[i + 1][1], color, strokeWidth);
  }
}

/// Draw WiFi signal arcs in the right portion of the heart.
void _drawWifiArcs(img.Image image, img.Color color,
    {required double strokeWidth}) {
  // Baseline and peak must match the ECG line
  final y0 = center * 0.98;           // same baseline as ECG
  final ekgPeakY = y0 - size * 0.17;  // same peak height as ECG spike
  final ekgEndX = size * 0.58;        // where the ECG flat line ends

  // Dot sits on the baseline, padded right of where the ECG ends
  final dotX = ekgEndX + size * 0.07;
  final dotY = y0;

  // Draw small dot at the origin
  _drawThickLine(image, dotX, dotY, dotX + 1, dotY, color, strokeWidth * 1.2);

  // Outermost arc radius = distance from baseline to ECG peak
  // so the top of the WiFi arcs aligns with the ECG spike
  final maxRadius = dotY - ekgPeakY;
  final arcStep = maxRadius / 3;

  // Arcs sweep symmetrically upward (centered at -π/2 = straight up)
  const arcStart = -math.pi * 0.78; // upper-left
  const arcEnd = -math.pi * 0.22;   // upper-right

  for (var i = 1; i <= 3; i++) {
    final radius = i * arcStep;
    _drawArc(image, dotX, dotY, radius, arcStart, arcEnd, color,
        strokeWidth * 0.85);
  }
}
