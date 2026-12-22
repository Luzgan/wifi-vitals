import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/core/utils/wifi_utils.dart';
import 'package:wifi_measure/data/models/ping_result.dart';
import 'package:wifi_measure/data/services/dns_service.dart';
import 'package:wifi_measure/data/services/wifi_info_service.dart';
import 'package:wifi_measure/features/dashboard/providers/metric_history.dart';
import 'package:wifi_measure/platform/wifi_platform_channel.dart';

class _Android extends WifiPlatformChannel {
  final Map<String, dynamic>? info;
  final List<Map<String, dynamic>>? nearby;
  _Android({this.info, this.nearby});

  @override
  Future<Map<String, dynamic>?> getWifiInfo() async => info;
  @override
  Future<List<Map<String, dynamic>>?> scanWifiNetworks() async => nearby;
}

const _home = {
  'ssid': 'Home',
  'bssid': 'aa',
  'rssi': -81,
  'frequency': 2437,
  'linkSpeed': -1.0,
  'txLinkSpeed': -1.0,
  'rxLinkSpeed': 72.0,
  'capabilities': '[RSN-SAE-CCMP-128][ESS]',
  'wifiStandard': 8,
  'hasInternet': false,
  'inUse': false,
};

PingResult _round(int received) => PingResult(
      averageLatency: 10,
      jitter: 1,
      sent: 3,
      received: received,
    );

void main() {
  group('security', () {
    const names = {
      '[RSN-SAE-CCMP-128][ESS]': 'WPA3',
      '[RSN-SAE+FT/SAE-CCMP-128][ESS][MFPR][MFPC]': 'WPA3',
      '[RSN-EAP_SUITE_B_192-GCMP-256][ESS]': 'WPA3',
      '[WPA2-PSK-CCMP-128][RSN-PSK+SAE-CCMP-128][ESS]': 'WPA2/WPA3',
      '[WPA2-PSK-CCMP-128][RSN-PSK-CCMP-128][ESS]': 'WPA2',
      '[WPA-PSK-TKIP][WPA2-PSK-CCMP-128][ESS]': 'WPA2',
      '[WPA-PSK-TKIP][ESS]': 'WPA',
      '[WEP][ESS]': 'WEP',
      '[RSN-OWE-CCMP-128][ESS]': 'Enhanced Open',
      '[ESS][WPS]': 'Open',
    };
    for (final MapEntry(key: capabilities, value: name) in names.entries) {
      test('$capabilities is $name',
          () => expect(securityName(capabilities), name));
    }
    test('unknown stays unknown', () {
      expect(securityName(null), isNull);
      expect(securityName(''), isNull);
    });
  });

  test('WiFi standards', () {
    expect(wifiStandardName(6, frequency: 5180), startsWith('WiFi 6 '));
    expect(wifiStandardName(6, frequency: 5975), startsWith('WiFi 6E '));
    expect(wifiStandardName(7), contains('802.11ad'));
    expect(wifiStandardName(8), startsWith('WiFi 7 '));
    expect(wifiStandardName(0), isNull);
    expect(wifiStandardName(null), isNull);
  });

  test('channels that overlap', () {
    const ch1 = 2412, ch5 = 2432, ch6 = 2437, ch13 = 2472, ch14 = 2484;
    expect(channelsOverlap(ch1, ch5), isTrue);
    expect(channelsOverlap(ch1, ch6), isFalse);
    expect(channelsOverlap(ch13, ch14), isTrue);
    expect(channelsOverlap(5180, 5180), isTrue);
    expect(channelsOverlap(5180, 5200), isFalse);
  });

  group('what Android reports', () {
    test('becomes plain values', () async {
      final wifi = (await WifiInfoService(channel: _Android(info: _home))
          .getCurrentWifiInfo())!;
      expect(wifi.security, 'WPA3');
      expect(wifi.channel, 6);
      expect(wifi.wifiStandard, startsWith('WiFi 7'));
      expect(wifi.linkSpeed, isNull);
      expect(wifi.txLinkSpeed, isNull);
      expect(wifi.rxLinkSpeed, 72);
      expect(wifi.hasInternet, isFalse);
      expect(wifi.inUse, isFalse);
    });

    Future<int?> congestion(List<Map<String, dynamic>>? nearby) =>
        WifiInfoService(
          channel: _Android(info: _home, nearby: nearby),
          hasScan: true,
        ).getChannelCongestion();

    test('counts the networks that overlap, without our own', () async {
      expect(
        await congestion([
          {'bssid': 'aa', 'frequency': 2437},
          {'bssid': 'bb', 'frequency': 2437},
          {'bssid': 'cc', 'frequency': 2417}, // four channels away
          {'bssid': 'dd', 'frequency': 2412}, // five
          {'bssid': 'ee', 'frequency': 5180},
        ]),
        2,
      );
    });

    test('no list is not "0 networks"', () async {
      expect(await congestion([]), isNull);
      expect(await congestion(null), isNull);
    });
  });

  group('DNS', () {
    test('a failed lookup has no time', () async {
      final dns = DnsService(
          lookup: (_) async => throw const SocketException('no address'));
      expect((await dns.measureMultipleDns()).map((r) => r.resolutionTimeMs),
          everyElement(isNull));
    });

    test('a lookup that works has one', () async {
      final dns = DnsService(lookup: (_) async => []);
      final results = await dns.measureMultipleDns();
      expect(results, hasLength(3));
      expect(results.map((r) => r.resolutionTimeMs), everyElement(isNotNull));
    });
  });

  group('packet loss', () {
    test('one lost ping among many is a small number', () {
      final window = PacketLossWindow();
      for (var i = 0; i < 33; i++) {
        window.add(_round(i == 5 ? 2 : 3));
      }
      expect(window.percent, closeTo(1.01, 0.01));
    });

    test('waits until there are enough pings', () {
      final window = PacketLossWindow();
      expect(window.percent, isNull);
      for (var i = 0; i < 8; i++) {
        window.add(_round(2));
      }
      expect(window.percent, isNull);
      window.add(_round(2));
      expect(window.percent, closeTo(33.3, 0.1));
    });

    test('no answer at all is 100% right away', () {
      final window = PacketLossWindow()..add(const PingResult.noAnswer(3));
      expect(window.percent, 100);
    });

    test('old pings are forgotten', () {
      final window = PacketLossWindow();
      for (var i = 0; i < 10; i++) {
        window.add(_round(0));
      }
      for (var i = 0; i < 40; i++) {
        window.add(_round(3));
      }
      expect(window.percent, 0);
    });

    test('rounds without pings do not count', () {
      final window = PacketLossWindow()..add(PingResult.notMeasured);
      expect(window.percent, isNull);
    });
  });

  test('every round adds one value to every chart', () {
    var history = const MetricHistory();
    for (var i = 0; i < 14; i++) {
      // The same signal every time, and latency only now and then.
      history = history.add(signal: -50, latency: i.isEven ? 10 : null);
      final length = i < 10 ? i + 1 : 10;
      for (final list in [
        history.signal,
        history.latency,
        history.jitter,
        history.rxSpeed,
        history.txSpeed,
        history.packetLoss,
        history.stability,
      ]) {
        expect(list, hasLength(length));
      }
    }
    expect(history.stability.last, 100);
  });
}
