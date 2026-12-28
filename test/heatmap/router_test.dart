import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/models/router_spot.dart';
import 'package:wifi_measure/features/heatmap/data/models/survey_floor.dart';
import 'package:wifi_measure/features/heatmap/presentation/survey_screen.dart';
import 'package:wifi_measure/features/heatmap/presentation/widgets/router_pin.dart';

import '../pictures.dart';
import 'home_on_screen.dart';
import 'survey_fakes.dart';

/// Placing routers with fingers on the real screen.
void main() {
  late MemoryDatabase db;
  late FakeWifi wifi;

  setUpAll(loadFonts);
  setUp(() {
    db = MemoryDatabase();
    wifi = FakeWifi();
  });

  Future<void> show(
    WidgetTester tester, {
    bool asks = false,
    bool viewing = false,
  }) =>
      showOnPhone(
        tester,
        SurveyScreen(
            mapId: 'home',
            sessionId: 'survey',
            asksForRouter: asks,
            viewing: viewing),
        db: db,
        wifi: wifi,
      );

  Future<int> addRouter(double x, double y, {int floor = 0}) => db
      .addRouter(RouterSpot(sessionId: 'survey', floor: floor, x: x, y: y));

  Future<void> tapPlan(WidgetTester tester, double x, double y) async {
    await tester.tapAt(on(tester, x, y));
    await settle(tester);
  }

  /// The middle of the pin at a place.
  Offset pinAt(WidgetTester tester, double x, double y) =>
      tester.getTopLeft(plan()) +
      RouterPin.at(view(tester), x, y).body.center;

  (double, double) placeOf(int i) => (
        (db.routers[i].x * 10).round() / 10,
        (db.routers[i].y * 10).round() / 10
      );

  testWidgets('from the question to the first room', (tester) async {
    await addHome(db, measured: false);
    await show(tester, asks: true);
    expect(find.text('Where\'s your router?'), findsOneWidget);
    expect(find.textContaining('You can also do this later.'), findsOneWidget);
    expect(find.text('Router'), findsNothing);
    expect(painter(tester).marked, isEmpty);
    final size = tester.getSize(plan());
    await saveScreen(tester, 'router_1_ask');

    await tapPlan(tester, 0.8, 0.7);
    expect(placeOf(0), (0.8, 0.7));
    expect(find.text('Router'), findsOneWidget);
    expect(find.text('Living room'), findsOneWidget);
    await saveScreen(tester, 'router_2_placed');

    await tapPlan(tester, 3.7, 7.5);
    expect(placeOf(0), (3.7, 7.5));
    expect(find.text('Hall'), findsOneWidget);
    expect(wifi.readings, 0);

    await tapText(tester, 'Done');
    expect(find.text('Room 1 of 5'), findsOneWidget);
    expect(find.text('Router'), findsOneWidget);
    expect(db.routers, hasLength(1));
    // Nothing on the screen moved meanwhile.
    expect(tester.getSize(plan()), size);
    await saveScreen(tester, 'router_3_measure');
  });

  testWidgets('it can be skipped, and placed later', (tester) async {
    await addHome(db, measured: false);
    await show(tester, asks: true);
    await tapText(tester, 'Skip');
    expect(find.text('Room 1 of 5'), findsOneWidget);
    await tapText(tester, 'Router');
    expect(find.text('Tap its spot on the plan.'), findsOneWidget);
    await tapText(tester, 'Cancel');
    expect(find.text('Room 1 of 5'), findsOneWidget);
    expect(db.routers, isEmpty);
  });

  testWidgets('a finger drags the pin', (tester) async {
    await addHome(db, measured: false);
    await addRouter(1, 1);
    await show(tester);
    await tapText(tester, 'Router');
    await drag(tester, pinAt(tester, 1, 1),
        pinAt(tester, 1, 1) + Offset(view(tester).scale * 5, 0));
    expect(placeOf(0), (6.0, 1.0));
    expect(find.text('Kitchen'), findsOneWidget);
    // It cannot be lost next to the plan.
    await drag(tester, pinAt(tester, 6, 1), const Offset(180, 779));
    final tip = view(tester).toCanvas(db.routers[0].x, db.routers[0].y);
    expect(
        (Offset.zero & tester.getSize(plan())).inflate(1).contains(tip), isTrue);
    expect(find.text('Outside your rooms'), findsOneWidget);
    await saveScreen(tester, 'router_4_outside');
  });

  testWidgets('a drag next to the pin still changes the floor',
      (tester) async {
    await addHome(db, measured: false);
    await addRouter(1, 1);
    await show(tester);
    await tapText(tester, 'Router');
    final center = on(tester, 6, 6);
    await drag(tester, center, center - const Offset(140, 0));
    expect(find.text('No router on this floor'), findsOneWidget);
    expect(placeOf(0), (1.0, 1.0));
  });

  testWidgets('several, also on another floor', (tester) async {
    await addHome(db);
    await addRouter(0.8, 0.7);
    await show(tester);
    await tapText(tester, 'Router');
    await tapText(tester, 'Add another');
    expect(find.text('Where\'s the next one?'), findsOneWidget);
    await saveScreen(tester, 'router_5_next');
    await tapPlan(tester, 8.3, 7.4);
    expect(find.text('Router 2 of 2'), findsOneWidget);
    expect(find.text('Bedroom'), findsOneWidget);
    await saveScreen(tester, 'router_6_two');

    // A tap on the other one chooses it, and does not move this one.
    await tester.tapAt(pinAt(tester, 0.8, 0.7));
    await settle(tester);
    expect(find.text('Router 1 of 2'), findsOneWidget);
    expect(db.routers, hasLength(2));

    await tester.tap(find.byTooltip('Floor above'));
    await settle(tester);
    expect(find.textContaining('They\'re on another floor.'), findsOneWidget);
    await saveScreen(tester, 'router_7_upstairs');
    await tapPlan(tester, 2, 2);
    expect(db.routers.last.floor, 1);
    expect(find.text('Router 3 of 3'), findsOneWidget);
    expect(find.text('Tap another spot to move it.'), findsOneWidget);
    await tapText(tester, 'Remove');
    expect(db.routers, hasLength(2));
    expect(find.text('No router on this floor'), findsOneWidget);

    // The survey goes on where it was.
    await tapText(tester, 'Done');
    expect(find.text('Floor 1 of 2'), findsOneWidget);
    expect(find.text('Room 5 of 5'), findsOneWidget);
    await saveScreen(tester, 'router_8_measure');
  });

  testWidgets('without the last one it asks again, but not to skip',
      (tester) async {
    await addHome(db);
    await addRouter(1, 1);
    await show(tester);
    await tapText(tester, 'Router');
    await tapText(tester, 'Remove');
    expect(find.text('Where\'s your router?'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    await tapText(tester, 'Done');
    expect(find.text('Room 5 of 5'), findsOneWidget);
  });

  testWidgets('a tap on the pin measures there', (tester) async {
    await addHome(db, measured: false);
    await addRouter(1, 1);
    await show(tester);
    await measure(tester, 1, 1);
    expect(db.points, hasLength(1));
    expect(painter(tester).routersOnTop, isFalse);
    expect(placeOf(0), (1.0, 1.0));
    await saveScreen(tester, 'router_9_reading_at_it');
    // The router can still be found among the readings.
    await tapText(tester, 'Router');
    expect(painter(tester).routersOnTop, isTrue);
  });

  testWidgets('placing it stops measuring', (tester) async {
    await addHome(db);
    await show(tester);
    await tester.tapAt(on(tester, 7, 7));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Router'));
    await tester.pump(const Duration(seconds: 7));
    await settle(tester);
    expect(db.points, hasLength(homeSpots.length));
    expect(find.text('Where\'s your router?'), findsOneWidget);
  });

  testWidgets('back goes one step, and asks nothing', (tester) async {
    await addHome(db);
    await addRouter(1, 1);
    await show(tester);
    await tapText(tester, 'Router');
    await tapText(tester, 'Add another');
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.text('Add another'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Room 5 of 5'), findsOneWidget);
    expect(find.text('Finish this survey?'), findsNothing);
  });

  testWidgets('in a finished survey it can be moved too', (tester) async {
    await addHome(db);
    await addRouter(1, 1);
    await show(tester, viewing: true);
    expect(find.text('Survey of 21 Dec 2026'), findsOneWidget);
    await saveScreen(tester, 'router_10_view');
    await tapText(tester, 'Router');
    await tapPlan(tester, 4, 1);
    await tapText(tester, 'Done');
    expect(placeOf(0), (4.0, 1.0));
    expect(find.textContaining('Weakest spot'), findsOneWidget);
    expect(wifi.readings, 0);
  });

  testWidgets('colors stay when a router moves', (tester) async {
    await addHome(db);
    await addRouter(1, 1);
    await show(tester);
    final colors = painter(tester).colors;
    expect(colors, isNotNull);
    await tapText(tester, 'Router');
    await tapPlan(tester, 4, 1);
    expect(painter(tester).colors, same(colors));
  });

  testWidgets('a floor without rooms has no place for it', (tester) async {
    await addHome(db);
    await db.saveFloor(SurveyFloor.named('home', 2));
    await show(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Floor above'));
      await settle(tester);
    }
    await tapText(tester, 'Router');
    expect(find.text('No rooms on this floor'), findsOneWidget);
    await tester.tapAt(tester.getCenter(plan()));
    await settle(tester);
    expect(db.routers, isEmpty);
    await saveScreen(tester, 'router_11_no_rooms');
  });

  testWidgets('close to the upper edge the pin hangs below its tip',
      (tester) async {
    await addHome(db, measured: false);
    await show(tester);
    final top = RouterPin.at(view(tester), 1, 1);
    expect(top.body.bottom, lessThan(top.tip.dy));
    final edge = view(tester).toPlan(const Offset(100, 12));
    final pin = RouterPin.at(view(tester), edge.dx, edge.dy);
    expect(pin.body.top, greaterThan(pin.tip.dy));
  });
}
