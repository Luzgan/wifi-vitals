import 'dart:io';

class DnsResult {
  final String hostname;
  final double resolutionTimeMs;

  const DnsResult({required this.hostname, required this.resolutionTimeMs});
}

class DnsService {
  Future<DnsResult> measureDnsResolution({
    String hostname = 'google.com',
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      await InternetAddress.lookup(hostname);
    } catch (_) {
      // DNS resolution failed
    }
    stopwatch.stop();
    return DnsResult(
      hostname: hostname,
      resolutionTimeMs: stopwatch.elapsedMicroseconds / 1000.0,
    );
  }

  Future<List<DnsResult>> measureMultipleDns() async {
    final hosts = ['google.com', 'cloudflare.com', 'amazon.com'];
    final results = <DnsResult>[];
    for (final host in hosts) {
      results.add(await measureDnsResolution(hostname: host));
    }
    return results;
  }
}
