import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../data/services/signal_map.dart';
import 'signal_color.dart';

/// Turn a signal map into a picture with one pixel per square, the top row
/// first. Null for an empty map.
Future<ui.Image?> renderSignal(SignalMap map) {
  if (map.isEmpty) return Future.value();
  final SignalMap(:columns, :rows) = map;
  final pixels = Uint8List(columns * rows * 4);
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      final from = (rows - 1 - row) * columns + column;
      final alpha = map.opacity[from];
      if (alpha == 0) continue;
      final color = signalColor(map.signal[from]);
      final to = (row * columns + column) * 4;
      // The engine expects colors that are already multiplied by the alpha.
      pixels[to] = (color.r * alpha * 255).round();
      pixels[to + 1] = (color.g * alpha * 255).round();
      pixels[to + 2] = (color.b * alpha * 255).round();
      pixels[to + 3] = (alpha * 255).round();
    }
  }
  final image = Completer<ui.Image?>();
  ui.decodeImageFromPixels(
      pixels, columns, rows, ui.PixelFormat.rgba8888, image.complete);
  return image.future;
}
