import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wifi_measure/core/theme/app_theme.dart';
import 'package:wifi_measure/data/services/service_providers.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_map.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/floor_painter.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/map_view.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

import '../pictures.dart';
import 'survey_fakes.dart';

/// A home to test with, and fingers for its plan.

/// A flat of 9 x 8 m with an L-shaped living room, and a bedroom upstairs.
const homeBoxes = [
  ('Living room', 0, 0.0, 0.0, 5.0, 4.0),
  ('Living room', 0, 0.0, 4.0, 2.5, 2.0),
  ('Kitchen', 0, 5.0, 0.0, 4.0, 3.0),
  ('Hall', 0, 2.5, 4.0, 2.5, 4.0),
  ('Bathroom', 0, 5.0, 3.0, 4.0, 2.0),
  ('Bedroom', 0, 5.0, 5.0, 4.0, 3.0),
  ('Office', 1, 0.0, 0.0, 5.0, 4.0),
  ('Bedroom 2', 1, 5.0, 0.0, 4.0, 4.0),
];

/// Measured places. The router is in the lower left corner.
const homeSpots = [
  (0, 1.0, 1.0),
  (0, 3.8, 1.2),
  (0, 1.2, 4.8),
  (0, 3.0, 2.8),
  (0, 6.8, 1.4),
  (0, 3.7, 6.0),
  (0, 7.0, 4.0),
  (1, 2.0, 2.0),
];

/// The map "Home" with the survey "survey" of 21 December 2026.
Future<void> addHome(MemoryDatabase db, {bool measured = true}) async {
  await db.createMap(SurveyMap(
      id: 'home', name: 'Home', createdAt: DateTime(2026, 12, 20)));
  await db.createSession(HeatmapSession(
      id: 'survey', mapId: 'home', createdAt: DateTime(2026, 12, 21, 14)));
  for (final (name, floor, left, bottom, width, height) in homeBoxes) {
    await db.addRoom(Room(
      mapId: 'home',
      floor: floor,
      name: name,
      left: left,
      bottom: bottom,
      width: width,
      height: height,
    ));
  }
  await db.saveFloor(SurveyFloor.named('home', 1));
  if (!measured) return;
  for (final (floor, x, y) in homeSpots) {
    final rssi =
        (-38 - math.sqrt(x * x + y * y) * 5.5 - floor * 14).round();
    await db.addPoint(rssi < -84
        ? HeatmapPoint.noConnection(
            sessionId: 'survey',
            floor: floor,
            x: x,
            y: y,
            timestamp: DateTime(2026))
        : HeatmapPoint(
            sessionId: 'survey',
            floor: floor,
            x: x,
            y: y,
            rssi: rssi,
            ssid: 'Home',
            bssid: 'aa',
            frequency: 5180,
            timestamp: DateTime(2026)));
  }
}

/// Let the colors be drawn, which happens outside the test's clock.
Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pumpAndSettle();
}

/// Show [screen] on a phone.
Future<void> showOnPhone(
  WidgetTester tester,
  Widget screen, {
  required MemoryDatabase db,
  required FakeWifi wifi,
}) async {
  usePhoneScreen(tester);
  await tester.pumpWidget(photographed(ProviderScope(
    overrides: [
      heatmapDatabaseProvider.overrideWithValue(db),
      wifiInfoServiceProvider.overrideWithValue(wifi),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: screen,
    ),
  )));
  await settle(tester);
}

Finder plan() => find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is FloorPainter);
FloorPainter painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(plan()).painter! as FloorPainter;
MapView view(WidgetTester tester) => painter(tester).view;

/// Where a place on the plan is on the screen.
Offset on(WidgetTester tester, double x, double y) =>
    tester.getTopLeft(plan()) + view(tester).toCanvas(x, y);

Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
  final finger = await tester.startGesture(from);
  for (var i = 1; i <= 10; i++) {
    await finger.moveTo(Offset.lerp(from, to, i / 10)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await finger.up();
  await tester.pumpAndSettle();
}

/// Tap a place, stand there for 6 seconds.
Future<void> measure(WidgetTester tester, double x, double y) async {
  await tester.tapAt(on(tester, x, y));
  await tester.pump(const Duration(seconds: 7));
  await settle(tester);
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await settle(tester);
}

Future<void> tapPlus(WidgetTester tester, String description) async {
  await tester.tap(find.byTooltip(description).first);
  await settle(tester);
}
