import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/core/utils/signal_utils.dart';

void main() {
  group('Signal Utils', () {
    test('rssiToQuality returns correct quality levels', () {
      expect(rssiToQuality(-30), SignalQuality.excellent);
      expect(rssiToQuality(-55), SignalQuality.good);
      expect(rssiToQuality(-70), SignalQuality.fair);
      expect(rssiToQuality(-75), SignalQuality.poor);
    });

    test('rssiToPercentage clamps to 0-100', () {
      expect(rssiToPercentage(-30), 100);
      expect(rssiToPercentage(-100), 0);
      expect(rssiToPercentage(-65), closeTo(50, 5));
    });

    test('frequencyToChannel returns correct channels', () {
      expect(frequencyToChannel(2412), 1);
      expect(frequencyToChannel(2437), 6);
      expect(frequencyToChannel(5180), 36);
    });

    test('frequencyToBand returns correct band string', () {
      expect(frequencyToBand(2412), '2.4 GHz');
      expect(frequencyToBand(5180), '5 GHz');
      expect(frequencyToBand(6000), '6 GHz');
    });
  });
}
