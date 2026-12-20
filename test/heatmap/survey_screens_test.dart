import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_measure/core/theme/app_theme.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_point.dart';
import 'package:wifi_measure/features/heatmap/data/models/heatmap_session.dart';
import 'package:wifi_measure/features/heatmap/data/models/room_label.dart';
import 'package:wifi_measure/features/heatmap/data/services/idw_service.dart';
import 'package:wifi_measure/features/heatmap/presentation/recording_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/session_detail_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/step_calibration_sheet.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/heatmap_painter.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/survey_image.dart';
import 'package:wifi_measure/features/heatmap/providers/heatmap_providers.dart';

import '../pictures.dart';
import 'survey_fakes.dart';

/// Rows through a flat with the router in one corner, and a dead zone in the
/// opposite one.
List<HeatmapPoint> _flat() {
  final points = <HeatmapPoint>[];
  for (var row = 0; row < 5; row++) {
    for (var i = 0; i <= 8; i++) {
      final x = (row.isEven ? i : 8 - i) * 1.1;
      final y = row * 1.5;
      final rssi = -38 - (math.sqrt(x * x + y * y) * 5).round();
      final at = DateTime(2026, 12, 20, 14, 0, points.length);
      points.add(rssi < -86
          ? HeatmapPoint.noConnection(
              id: points.length, sessionId: 'a', x: x, y: y, timestamp: at)
          : HeatmapPoint(
              id: points.length,
              sessionId: 'a',
              x: x,
              y: y,
              rssi: rssi,
              ssid: 'Home',
              bssid: 'aa',
              frequency: 5180,
              timestamp: at,
            ));
    }
  }
  return points;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryDatabase db;

  setUpAll(loadFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = MemoryDatabase();
  });

  group('recording screen', () {
    late FakePosition position;
    late HeatmapRecordingNotifier survey;

    Future<void> open(WidgetTester tester) async {
      usePhoneScreen(tester);
      position = FakePosition();
      survey = HeatmapRecordingNotifier(
        db: db,
        wifiService: FakeWifi(),
        positionService: position,
        keepScreenOn: (_) {},
      );
      await tester.pumpWidget(photographed(ProviderScope(
        overrides: [
          heatmapDatabaseProvider.overrideWithValue(db),
          heatmapRecordingProvider.overrideWith((ref) => survey),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const RecordingScreen())),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
    }

    /// Let the last pause between two readings run out.
    Future<void> finish(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(RecordingScreen), findsNothing);
      expect(position.sensorsOn, isFalse);
      expect(survey.state.phase, RecordingPhase.idle);
    }

    testWidgets('back asks, and "Delete" deletes', (tester) async {
      await open(tester);
      position.moveTo(3, 0);
      await tester.pump(const Duration(seconds: 1));
      await saveScreen(tester, 'recording');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave this survey?'), findsOneWidget);
      await saveScreen(tester, 'recording_leave');

      await tester.tap(find.text('Delete'));
      await finish(tester);
      expect(db.sessions, isEmpty);
      expect(db.points, isEmpty);
    });

    testWidgets('"Keep recording" changes nothing', (tester) async {
      await open(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep recording'));
      await tester.pumpAndSettle();
      expect(survey.state.phase, RecordingPhase.recording);

      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await finish(tester);
      expect(db.sessions, hasLength(1));
    });

    testWidgets('saving near the start asks whether it is the same spot',
        (tester) async {
      await open(tester);
      for (final (x, y) in [(0.0, 4.0), (4.0, 4.0), (1.0, 1.0)]) {
        position.moveTo(x, y);
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.tap(find.text('Stop & Save'));
      await tester.pumpAndSettle();
      expect(find.text('Are you back where you started?'), findsOneWidget);
      expect(find.textContaining('1.4 m'), findsOneWidget);
      await saveScreen(tester, 'recording_same_spot');
      await tester.tap(find.text('No, leave it'));
      await finish(tester);
      expect(db.points.last.x, 1);
    });

    testWidgets('a hidden app pauses the survey', (tester) async {
      await open(tester);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(survey.state.phase, RecordingPhase.paused);
      expect(position.counting, isFalse);
      expect(find.text('Resume'), findsOneWidget);
      expect(find.textContaining('Go on from this spot'), findsOneWidget);
      await saveScreen(tester, 'recording_paused');
      await survey.discard();
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('survey view', () {
    late CanvasTransform map;
    late Rect mapArea;

    Future<void> open(WidgetTester tester) async {
      usePhoneScreen(tester);
      db.sessions['a'] = HeatmapSession(
          id: 'a', name: 'Survey 12/20 14:00', createdAt: DateTime(2026, 12, 20));
      db.points.addAll(_flat());
      db.labels.add(const RoomLabel(
          id: 1, sessionId: 'a', x: 2, y: 1.5, name: 'Living room'));
      await tester.pumpWidget(photographed(ProviderScope(
        overrides: [heatmapDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          home: const SessionDetailScreen(sessionId: 'a'),
        ),
      )));
      await tester.pumpAndSettle();
      mapArea = tester.getRect(find.byType(InteractiveViewer));
      map = CanvasTransform.compute(
          grid: const IdwService().compute(db.points), size: mapArea.size)!;
    }

    Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
      final finger = await tester.startGesture(from);
      for (var i = 1; i <= 10; i++) {
        await finger.moveTo(Offset.lerp(from, to, i / 10)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pumpAndSettle();
    }

    void expectWall(Offset start, Offset end) {
      final wall = db.walls.single;
      expect((Offset(wall.x1, wall.y1) - start).distance, lessThan(0.05),
          reason: 'starts at (${wall.x1}, ${wall.y1}), should be $start');
      expect((Offset(wall.x2, wall.y2) - end).distance, lessThan(0.05),
          reason: 'ends at (${wall.x2}, ${wall.y2}), should be $end');
    }

    testWidgets('a wall drawn in Path view is where the finger was',
        (tester) async {
      await open(tester);
      await saveScreen(tester, 'survey_heatmap');
      await tester.tap(find.text('Path'));
      await tester.tap(find.text('Wall'));
      await tester.pumpAndSettle();

      const from = Offset(90, 200), to = Offset(190, 300);
      await drag(tester, mapArea.topLeft + from, mapArea.topLeft + to);
      expectWall(map.toWorld(from), map.toWorld(to));
      await saveScreen(tester, 'survey_path_wall');
    });

    testWidgets('the zoom stays while walls are drawn', (tester) async {
      await open(tester);
      final zoom = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      zoom.value = Matrix4.diagonal3Values(2, 2, 1);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wall'));
      await tester.pumpAndSettle();
      expect(zoom.value.getMaxScaleOnAxis(), 2);

      const from = Offset(90, 200), to = Offset(190, 300);
      await drag(tester, mapArea.topLeft + from, mapArea.topLeft + to);
      expect(zoom.value.getMaxScaleOnAxis(), 2);
      expectWall(map.toWorld(from / 2), map.toWorld(to / 2));
    });

    testWidgets('leaving while a wall is being stored is fine',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Wall'));
      await tester.pumpAndSettle();
      final finger =
          await tester.startGesture(mapArea.topLeft + const Offset(90, 200));
      await finger.moveBy(const Offset(60, 60));
      await finger.moveBy(const Offset(60, 60));
      await finger.up();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('a survey without readings says so', (tester) async {
      usePhoneScreen(tester);
      db.sessions['b'] = HeatmapSession(
          id: 'b', name: 'Empty', createdAt: DateTime(2026, 12, 20));
      await tester.pumpWidget(ProviderScope(
        overrides: [heatmapDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: SessionDetailScreen(sessionId: 'b')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('No readings in this survey'), findsOneWidget);
    });

    testWidgets('readings marked as another floor are shown', (tester) async {
      db.points.add(_flat().first.copyWith(id: 900, x: 1, y: 1, floor: -1));
      await open(tester);
      expect(find.text('${db.points.length}'), findsOneWidget);
    });
  });

  group('exported picture', () {
    test('has the whole survey, a scale and a legend', () async {
      final points = _flat();
      final image = await renderSurveyImage(
        title: 'Survey 12/20 14:00',
        createdAt: DateTime(2026, 12, 20, 14),
        painter: HeatmapPainter(
          grid: const IdwService().compute(points),
          points: points,
          labels: const [
            RoomLabel(sessionId: 'a', x: 2, y: 1.5, name: 'Living room'),
          ],
        ),
      );
      expect(image.width, 1200);

      // White in the corner, so it can be read on a dark screen.
      final pixels = (await image.toByteData())!;
      expect(pixels.getUint32(0), 0xFFFFFFFF);
      await savePicture(image, 'export');
      image.dispose();
    });

    test('the scale bar has a round length that fits', () {
      expect(scaleBarMeters(20, 360), 2);
      expect(scaleBarMeters(5, 360), 10);
      expect(scaleBarMeters(300, 360), 0.5);
    });
  });

  group('step length from 10 steps', () {
    test('accepts a comma and a point', () {
      expect(parseStepLength('6,5'), closeTo(0.65, 1e-9));
      expect(parseStepLength(' 6.5 '), closeTo(0.65, 1e-9));
    });

    test('refuses what 10 steps cannot be', () {
      for (final text in ['', 'abc', '0', '-5', '1', '65']) {
        expect(parseStepLength(text), isNull, reason: text);
      }
    });

    testWidgets('a mistake is explained in the sheet', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(photographed(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showStepCalibrationSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '65');
      await tester.tap(find.text('Calculate & Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('between 3 and 10 meters'), findsOneWidget);
      await saveScreen(tester, 'calibration_error');
    });
  });
}
