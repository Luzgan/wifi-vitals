import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/accuracy_estimator.dart';

void main() {
  test('starts at half a meter', () {
    expect(AccuracyEstimator.radius(walked: 0, fromStart: 0), 0.5);
  });

  test('60 m straight ahead may be off by almost 11 m', () {
    expect(AccuracyEstimator.radius(walked: 60, fromStart: 60),
        closeTo(10.7, 1e-9));
  });

  test('walking back takes most of the error away, never all of it', () {
    final far = AccuracyEstimator.radius(walked: 30, fromStart: 30);
    final back = AccuracyEstimator.radius(walked: 60, fromStart: 0);
    expect(back, lessThan(far));
    expect(back, closeTo(1.7, 1e-9));
  });
}
