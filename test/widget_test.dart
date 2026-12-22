import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/core/utils/signal_utils.dart';

void main() {
  group('Signal Utils', () {
    test('rssiToQuality returns correct quality levels', () {
      expect(rssiToQuality(-30), SignalQuality.excellent);
      expect(rssiToQuality(-55), SignalQuality.good);
      expect(rssiToQuality(-70), SignalQuality.fair);
      expect(rssiToQuality(-75), SignalQuality.poor);
      expect(rssiToQuality(-81), SignalQuality.veryWeak);
      expect(qualityLabel(SignalQuality.veryWeak), 'Very weak');
    });

    test('rssiToPercentage clamps to 0-100', () {
      expect(rssiToPercentage(-30), 100);
      expect(rssiToPercentage(-100), 0);
      expect(rssiToPercentage(-65), closeTo(50, 5));
    });

    test('frequencyToChannel returns correct channels', () {
      expect(frequencyToChannel(2412), 1);
      expect(frequencyToChannel(2437), 6);
      expect(frequencyToChannel(2472), 13);
      expect(frequencyToChannel(2484), 14);
      expect(frequencyToChannel(5180), 36);
      expect(frequencyToChannel(5825), 165);
      expect(frequencyToChannel(5885), 177);
      expect(frequencyToChannel(5955), 1);
      expect(frequencyToChannel(6115), 33);
      expect(frequencyToChannel(900), isNull);
    });

    test('frequencyToBand returns correct band string', () {
      expect(frequencyToBand(2412), '2.4 GHz');
      expect(frequencyToBand(5180), '5 GHz');
      expect(frequencyToBand(6000), '6 GHz');
    });
  });
}
