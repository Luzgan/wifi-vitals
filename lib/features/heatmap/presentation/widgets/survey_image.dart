import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import 'heatmap_painter.dart';
import 'signal_color.dart';

const _width = 400.0;
const _margin = 20.0;
const _headerHeight = 72.0;
const _footerHeight = 88.0;
const _pixelRatio = 3.0;
const _ink = Color(0xFF1A1A2E);

/// Lengths a scale bar can have, in meters.
const _barLengths = [0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0];

/// The longest of [_barLengths] that fits into a quarter of the map.
@visibleForTesting
double scaleBarMeters(double pixelsPerMeter, double mapWidth) =>
    _barLengths.lastWhere(
      (m) => m * pixelsPerMeter <= mapWidth / 4,
      orElse: () => _barLengths.first,
    );

/// Draw a survey as a picture that makes sense on its own: white background,
/// name and date, the whole map, a scale bar and the color legend.
Future<ui.Image> renderSurveyImage({
  required String title,
  required DateTime createdAt,
  required HeatmapPainter painter,
}) {
  final grid = painter.grid;
  const mapWidth = _width - 2 * _margin;
  // As tall as the survey needs, but neither a strip nor a tower.
  final ratio = (grid.maxY - grid.minY) / (grid.maxX - grid.minX);
  final mapSize = Size(mapWidth, mapWidth * ratio.clamp(0.6, 1.8));
  final height = _headerHeight + mapSize.height + _footerHeight;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(_pixelRatio);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, _width, height),
    Paint()..color = Colors.white,
  );

  final when = '${createdAt.year}-${_two(createdAt.month)}-'
      '${_two(createdAt.day)} ${_two(createdAt.hour)}:'
      '${_two(createdAt.minute)}';
  _text(canvas, title, const Offset(_margin, 18),
      size: 18, weight: FontWeight.w700, maxWidth: mapWidth);
  _text(canvas, 'WiFi signal, $when', const Offset(_margin, 44),
      size: 12, color: _ink.withValues(alpha: 0.6), maxWidth: mapWidth);

  final map = const Offset(_margin, _headerHeight) & mapSize;
  canvas.save();
  canvas.translate(map.left, map.top);
  canvas.clipRect(Offset.zero & mapSize);
  painter.paint(canvas, mapSize);
  canvas.restore();
  canvas.drawRect(
    map,
    Paint()
      ..color = _ink.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke,
  );

  _scaleBar(canvas, map, painter);
  _legend(canvas, map.bottom + 46);

  final picture = recorder.endRecording();
  final image = picture.toImage(
    (_width * _pixelRatio).round(),
    (height * _pixelRatio).round(),
  );
  return image.whenComplete(picture.dispose);
}

void _scaleBar(Canvas canvas, Rect map, HeatmapPainter painter) {
  final transform =
      CanvasTransform.compute(grid: painter.grid, size: map.size);
  if (transform == null) return;

  final meters = scaleBarMeters(transform.scale, map.width);
  final length = meters * transform.scale;
  final y = map.bottom + 18;
  final paint = Paint()
    ..color = _ink
    ..strokeWidth = 2;
  canvas.drawLine(Offset(map.left, y), Offset(map.left + length, y), paint);
  for (final x in [map.left, map.left + length]) {
    canvas.drawLine(Offset(x, y - 4), Offset(x, y + 4), paint);
  }
  final label = meters < 1 ? '$meters m' : '${meters.round()} m';
  _text(canvas, label, Offset(map.left + length + 8, y - 8), size: 12);
}

void _legend(Canvas canvas, double top) {
  const bar = Rect.fromLTWH(_margin, 0, _width - 2 * _margin, 8);
  final rect = bar.translate(0, top);
  canvas.drawRRect(
    RRect.fromRectAndRadius(rect, const Radius.circular(4)),
    Paint()
      ..shader = const LinearGradient(
        colors: [signalWeak, signalMiddle, signalStrong],
      ).createShader(rect),
  );
  final y = rect.bottom + 6;
  _text(canvas, '-90 dBm, weak', Offset(rect.left, y), size: 11);
  _text(canvas, '-30 dBm, strong', Offset(rect.right, y),
      size: 11, alignRight: true);
}

void _text(
  Canvas canvas,
  String text,
  Offset position, {
  required double size,
  FontWeight weight = FontWeight.w500,
  Color color = _ink,
  double maxWidth = double.infinity,
  bool alignRight = false,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: appFontFamily,
        fontSize: size,
        fontWeight: weight,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '...',
  )..layout(maxWidth: maxWidth);
  painter.paint(
    canvas,
    alignRight ? position - Offset(painter.width, 0) : position,
  );
  painter.dispose();
}

String _two(int n) => n.toString().padLeft(2, '0');
