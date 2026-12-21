import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../providers/survey_controller.dart';
import 'floor_painter.dart';
import 'map_view.dart';
import 'signal_color.dart';
import 'signal_image.dart';
import 'survey_floor_data.dart';

const _width = 400.0;
const _margin = 20.0;
const _headerHeight = 72.0;
const _floorTitleHeight = 32.0;
const _footerHeight = 108.0;
const _pixelRatio = 3.0;

/// Lengths a scale bar can have, in meters.
const _barLengths = [0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0];

/// The longest of [_barLengths] that fits into a quarter of the map.
@visibleForTesting
double scaleBarMeters(double pixelsPerMeter, double mapWidth) =>
    _barLengths.lastWhere(
      (m) => m * pixelsPerMeter <= mapWidth / 4,
      orElse: () => _barLengths.first,
    );

/// Draw a survey as a picture that makes sense on its own: name and date,
/// every floor from top to bottom, a scale bar and the color legend.
Future<ui.Image> renderSurveyImage(SurveyState survey) async {
  final session = survey.session!;
  final floors = [
    for (final floor in survey.floors.reversed)
      if (FloorData.of(survey, floor.level) case final data
          when data.bounds != null)
        (floor: floor, data: data),
  ];

  // One scale for all floors, so that they can be compared.
  const mapWidth = _width - 2 * _margin;
  const inset = 12.0;
  final widest = floors
      .map((f) => f.data.bounds!.right - f.data.bounds!.left)
      .fold(4.0, math.max);
  final scale = (mapWidth - 2 * inset) / widest;
  final heights = [
    for (final f in floors)
      math.max(
          (f.data.bounds!.top - f.data.bounds!.bottom) * scale + 2 * inset,
          80.0),
  ];
  final height = _headerHeight +
      heights.fold(0.0, (sum, h) => sum + h + _floorTitleHeight) +
      _footerHeight;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(_pixelRatio);
  canvas.drawRect(
      Rect.fromLTWH(0, 0, _width, height), Paint()..color = Colors.white);

  final at = session.createdAt;
  _text(canvas, session.name, const Offset(_margin, 18),
      size: 18, weight: FontWeight.w700, maxWidth: mapWidth);
  _text(
      canvas,
      'WiFi signal, ${at.year}-${_two(at.month)}-${_two(at.day)}',
      const Offset(_margin, 44),
      size: 12,
      color: mapInk.withValues(alpha: 0.6),
      maxWidth: mapWidth);

  var top = _headerHeight;
  for (final (i, f) in floors.indexed) {
    _text(canvas, f.floor.name, Offset(_margin, top + 8),
        size: 14, weight: FontWeight.w700, maxWidth: mapWidth);
    top += _floorTitleHeight;

    final area = Rect.fromLTWH(_margin, top, mapWidth, heights[i]);
    final bounds = f.data.bounds!;
    canvas.save();
    canvas.clipRect(area);
    canvas.translate(area.left, area.top);
    FloorPainter(
      view: MapView(
        scale: scale,
        origin: Offset(
          area.width / 2 - (bounds.left + bounds.right) / 2 * scale,
          area.height / 2 + (bounds.bottom + bounds.top) / 2 * scale,
        ),
      ),
      rooms: f.data.rooms,
      walls: f.data.walls,
      labels: f.data.labels,
      points: f.data.points,
      signal: f.data.signal,
      colors: await renderSignal(f.data.signal),
      colorsOnlyInRooms: f.data.measuredOnlyInRooms,
    ).paint(canvas, area.size);
    canvas.restore();
    top += heights[i];
  }

  _scaleBar(canvas, top + 22, scale, mapWidth);
  _legend(canvas, top + 46);

  final picture = recorder.endRecording();
  try {
    return await picture.toImage(
      (_width * _pixelRatio).round(),
      (height * _pixelRatio).round(),
    );
  } finally {
    picture.dispose();
  }
}

void _scaleBar(Canvas canvas, double y, double scale, double mapWidth) {
  final meters = scaleBarMeters(scale, mapWidth);
  final end = _margin + meters * scale;
  final paint = Paint()
    ..color = mapInk
    ..strokeWidth = 2;
  canvas.drawLine(Offset(_margin, y), Offset(end, y), paint);
  for (final x in [_margin, end]) {
    canvas.drawLine(Offset(x, y - 4), Offset(x, y + 4), paint);
  }
  final label = meters < 1 ? '$meters m' : '${meters.round()} m';
  _text(canvas, label, Offset(end + 8, y - 8), size: 12);
}

void _legend(Canvas canvas, double top) {
  final bar = Rect.fromLTWH(_margin, top, _width - 2 * _margin, 8);
  canvas.drawRRect(
    RRect.fromRectAndRadius(bar, const Radius.circular(4)),
    Paint()
      ..shader = const LinearGradient(
        colors: [signalWeak, signalMiddle, signalStrong],
      ).createShader(bar),
  );
  final y = bar.bottom + 6;
  _text(canvas, '-90 dBm, weak', Offset(bar.left, y), size: 11);
  _text(canvas, '-30 dBm, strong', Offset(bar.right, y),
      size: 11, alignRight: true);
  _text(canvas, 'Faded: not measured nearby', Offset(bar.left, y + 18),
      size: 11, color: mapInk.withValues(alpha: 0.6));
}

void _text(
  Canvas canvas,
  String text,
  Offset position, {
  required double size,
  FontWeight weight = FontWeight.w500,
  Color color = mapInk,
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
      canvas, alignRight ? position - Offset(painter.width, 0) : position);
  painter.dispose();
}

String _two(int n) => n.toString().padLeft(2, '0');
