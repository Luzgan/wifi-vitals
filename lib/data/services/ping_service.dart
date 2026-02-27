import 'dart:io' show HttpClient, Platform;
import 'package:dart_ping/dart_ping.dart';
import '../models/ping_result.dart';

class PingService {
  Future<PingResult> measureLatency({
    String host = '8.8.8.8',
    int count = 5,
  }) async {
    if (Platform.isIOS) {
      return _measureHttpLatency(count: count);
    }
    return _measureIcmpLatency(host: host, count: count);
  }

  /// ICMP ping (Android). Uses raw sockets via dart_ping.
  Future<PingResult> _measureIcmpLatency({
    required String host,
    required int count,
  }) async {
    final ping = Ping(host, count: count);
    final results = <double>[];

    await for (final event in ping.stream) {
      if (event.response?.time != null) {
        results.add(event.response!.time!.inMicroseconds / 1000.0);
      }
    }

    return _buildResult(results, count);
  }

  /// HTTP-based latency fallback (iOS).
  ///
  /// iOS restricts raw ICMP sockets, so we measure round-trip time to a
  /// lightweight HTTP endpoint instead. Uses Cloudflare's trace endpoint
  /// which returns a tiny text response with minimal server-side processing.
  ///
  /// Note: HTTP latency is inherently higher than ICMP due to TLS and HTTP
  /// overhead. A warmup request absorbs the initial TLS handshake cost.
  Future<PingResult> _measureHttpLatency({
    String url = 'https://1.1.1.1/cdn-cgi/trace',
    required int count,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 5);
    final results = <double>[];

    try {
      // Warmup: establish TLS connection (not counted)
      try {
        final req = await client.getUrl(Uri.parse(url));
        final res = await req.close();
        await res.drain<void>();
      } catch (_) {
        // Warmup failure is fine — first measured request will absorb it
      }

      // Measured requests
      for (var i = 0; i < count; i++) {
        final sw = Stopwatch()..start();
        try {
          final req = await client.getUrl(Uri.parse(url));
          final res = await req.close();
          await res.drain<void>();
          sw.stop();
          results.add(sw.elapsedMicroseconds / 1000.0);
        } catch (_) {
          sw.stop();
          // Count as lost packet (not added to results)
        }
      }
    } finally {
      client.close();
    }

    return _buildResult(results, count);
  }

  /// Shared result builder for both ICMP and HTTP measurements.
  PingResult _buildResult(List<double> results, int count) {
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
