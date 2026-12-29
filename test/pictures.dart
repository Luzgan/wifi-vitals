import 'dart:io';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A phone with 360 x 780 points, like most Android phones.
void usePhoneScreen(WidgetTester tester) =>
    useScreen(tester, const Size(1080, 2340), 3);

void useScreen(WidgetTester tester, Size pixels, double pixelRatio) {
  tester.view.physicalSize = pixels;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
}

/// Load the fonts that the app has on a phone. Tests draw boxes without them.
Future<void> loadFonts() async {
  // .../bin/cache/artifacts/engine/linux-x64/flutter_tester
  final artifacts =
      File(Platform.resolvedExecutable).parent.parent.parent.path;
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final name in files) {
      final file = File('$artifacts/material_fonts/$name');
      if (!file.existsSync()) return;
      loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await loader.load();
  }

  // The theme asks for Inter, which the app does not bring along. Phones show
  // Roboto instead.
  for (final family in ['Roboto', 'Inter']) {
    await load(family, [
      'Roboto-Regular.ttf',
      'Roboto-Medium.ttf',
      'Roboto-Bold.ttf',
      'Roboto-Black.ttf',
    ]);
  }
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

/// Store a picture in build/screens, to look at after a test run.
Future<void> savePicture(ui.Image image, String name) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('build/screens/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
}

/// Wraps a screen so that [saveScreen] can take a picture of it.
Widget photographed(Widget child) =>
    RepaintBoundary(key: const ValueKey('photo'), child: child);

Future<void> saveScreen(WidgetTester tester, String name,
    {double pixelRatio = 2}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('photo')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    await savePicture(image, name);
    image.dispose();
  });
}
