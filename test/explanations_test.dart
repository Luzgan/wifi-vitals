import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wifi_measure/core/theme/app_theme.dart';
import 'package:wifi_measure/core/utils/metric_scales.dart';
import 'package:wifi_measure/core/utils/signal_utils.dart';
import 'package:wifi_measure/data/models/ping_result.dart';
import 'package:wifi_measure/features/dashboard/presentation/explanations.dart';
import 'package:wifi_measure/features/dashboard/presentation/widgets/explanation_sheet.dart';

import 'pictures.dart';

String _text(List<ExplanationItem> items) => [
      for (final item in items)
        if (item is ExplanationText)
          TextSpan(children: item.spans).toPlainText(),
    ].join('\n');

bool _hasScale(List<ExplanationItem> items) =>
    items.any((item) => item is ExplanationGauge);

PingResult _ping(double latency, [double jitter = 2]) => PingResult(
    averageLatency: latency, jitter: jitter, sent: 3, received: 3);

void main() {
  setUpAll(loadFonts);

  group('scales', () {
    const all = [
      signalScale,
      latencyScale,
      jitterScale,
      packetLossScale,
      receiveScale,
      sendScale,
      stabilityScale,
    ];

    test('have no gaps', () {
      for (final scale in all) {
        for (var i = 1; i < scale.zones.length; i++) {
          expect(scale.zones[i].start, scale.zones[i - 1].end);
        }
      }
    });

    test('a value beyond the end has the color of the end', () {
      expect(latencyScale.colorOf(12873), latencyScale.zones.last.color);
      expect(signalScale.colorOf(-100), signalScale.zones.first.color);
      expect(latencyScale.positionOf(12873), 1);
      expect(signalScale.positionOf(-100), 0);
    });

    test('a zone begins with its first value', () {
      expect(latencyScale.zoneOf(19.9).label, 'Excellent');
      expect(latencyScale.zoneOf(20).label, 'Good');
      expect(receiveScale.zoneOf(300).label, 'Excellent');
      expect(latencyScale.positionOf(20), 0.25);
      expect(latencyScale.positionOf(35), closeTo(0.375, 0.001));
    });

    test('the signal is called the same everywhere', () {
      for (var rssi = -100; rssi <= -20; rssi++) {
        final zone = signalScale.zoneOf(rssi.toDouble());
        expect(zone.label, qualityLabel(rssiToQuality(rssi)));
        expect(zone.color, qualityColor(rssiToQuality(rssi)));
      }
    });
  });

  group('stability', () {
    test('a steady connection that is slow', () {
      final text = _text(stabilityExplanation(95, rssi: -50, latency: 120));
      expect(text, contains('your connection is steady.'));
      expect(
          text,
          contains('Your latency is high (120 ms), so your connection can '
              'still feel slow. This score only shows how steady it is.'));
      expect(
          _text(stabilityExplanation(70, rssi: -80, latency: 120)),
          contains('Your signal is weak (-80 dBm) and your latency is high '
              '(120 ms), so'));
    });

    test('nothing about slow where it is not', () {
      for (final text in [
        _text(stabilityExplanation(95, rssi: -50, latency: 60)),
        _text(stabilityExplanation(95)),
        _text(stabilityExplanation(30, rssi: -80, latency: 120)),
      ]) {
        expect(text, isNot(contains('slow')));
      }
    });
  });

  group('without a value', () {
    test('over mobile data nothing is measured', () {
      for (final items in [
        latencyExplanation(PingResult.notMeasured),
        jitterExplanation(PingResult.notMeasured),
        packetLossExplanation(null, PingResult.notMeasured),
      ]) {
        expect(_text(items), contains('uses mobile data right now'));
        expect(_hasScale(items), isFalse);
      }
    });

    test('nothing answered', () {
      const ping = PingResult.noAnswer(3);
      expect(_text(latencyExplanation(ping)), contains('didn\'t answer'));
      expect(_text(jitterExplanation(ping)), contains('Too few answers'));
      expect(_text(packetLossExplanation(100, ping)),
          contains('If websites still open'));
    });

    test('the first rounds', () {
      expect(_text(packetLossExplanation(null, _ping(20))),
          contains('after about half a minute'));
    });

    test('a phone that gives no speed', () {
      for (final items in [
        receiveExplanation(null, rssi: -50),
        sendExplanation(null, rssi: -50),
      ]) {
        expect(_text(items), contains('doesn\'t give this speed'));
      }
    });
  });

  test('a download gets about half of the speed', () {
    String text(double speed) => _text(receiveExplanation(speed, rssi: -50));
    expect(text(433), contains('about half, around 220 Mbps. That\'s plenty'));
    expect(text(24), contains('around 12 Mbps. That\'s slow.'));
    expect(text(11530), contains('around 5770 Mbps.'));
  });

  test('a slow speed next to the router is no reason to move', () {
    for (final explanation in [receiveExplanation, sendExplanation]) {
      expect(_text(explanation(12, rssi: -45)),
          allOf(contains('saving power'), isNot(contains('Move closer'))));
      expect(_text(explanation(12, rssi: -75)),
          allOf(contains('Move closer'), isNot(contains('saving power'))));
    }
  });

  final popups = {
    'signal': ('Signal strength', '-64 dBm, fair',
        signalExplanation(-64, frequency: 5180)),
    'signal_estimated': ('Signal strength', '-52 dBm, good',
        signalExplanation(-52, estimated: true)),
    'latency': ('Latency', '34 ms', latencyExplanation(_ping(34))),
    'latency_high': ('Latency', '240 ms', latencyExplanation(_ping(240))),
    'jitter': ('Jitter', '8.4 ms', jitterExplanation(_ping(20, 8.4))),
    'loss_none': ('Packet loss', '0%', packetLossExplanation(0, _ping(20))),
    'loss_some': ('Packet loss', '7%', packetLossExplanation(7, _ping(20))),
    'loss_all': ('Packet loss', '100%',
        packetLossExplanation(100, const PingResult.noAnswer(3))),
    'receive': ('Receive', '433 Mbps', receiveExplanation(433, rssi: -50)),
    'receive_slow': ('Receive', '24 Mbps', receiveExplanation(24, rssi: -48)),
    'send': ('Send', '60 Mbps', sendExplanation(60, rssi: -50)),
    'stability': ('Stability', '92/100',
        stabilityExplanation(92, rssi: -50, latency: 120)),
  };
  for (final MapEntry(key: name, value: (title, subtitle, items))
      in popups.entries) {
    testWidgets('picture of $name', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(photographed(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: Scaffold(body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showExplanationSheet(
              context: context,
              title: title,
              subtitle: subtitle,
              subtitleColor: const Color(0xFF1A1A2E),
              items: items,
            ),
            child: const Text('Open'),
          ),
        )),
      )));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await saveScreen(tester, 'popup_$name');
    });
  }
}
