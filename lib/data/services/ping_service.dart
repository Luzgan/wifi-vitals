import 'package:dart_ping/dart_ping.dart';
import '../models/ping_result.dart';

class PingService {
  Future<PingResult> measureLatency({
    String host = '8.8.8.8',
    int count = 5,
  }) async {
    final ping = Ping(host, count: count);
    final results = <double>[];

    await for (final event in ping.stream) {
      if (event.response?.time != null) {
        results.add(event.response!.time!.inMicroseconds / 1000.0);
      }
    }

    if (results.isEmpty) {
      return const PingResult(
        averageLatency: null,
        packetLoss: 100.0,
        jitter: null,
      );
    }

    final avg = results.reduce((a, b) => a + b) / results.length;
    final packetLoss = ((count - results.length) / count) * 100;

    double? jitter;
    if (results.length > 1) {
      double jitterSum = 0;
      for (int i = 1; i < results.length; i++) {
        jitterSum += (results[i] - results[i - 1]).abs();
      }
      jitter = jitterSum / (results.length - 1);
    }

    return PingResult(
      averageLatency: avg,
      packetLoss: packetLoss,
      jitter: jitter,
    );
  }
}
