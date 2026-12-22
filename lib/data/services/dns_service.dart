import 'dart:io';

class DnsResult {
  final String hostname;

  /// Time of the lookup in ms. Null when it failed.
  final double? resolutionTimeMs;

  const DnsResult({required this.hostname, required this.resolutionTimeMs});
}

class DnsService {
  static const hosts = ['google.com', 'cloudflare.com', 'amazon.com'];
  static const _timeout = Duration(seconds: 5);

  final Future<List<InternetAddress>> Function(String host) _lookup;

  DnsService({Future<List<InternetAddress>> Function(String host)? lookup})
      : _lookup = lookup ?? InternetAddress.lookup;

  Future<DnsResult> measureDnsResolution({
    String hostname = 'google.com',
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      await _lookup(hostname).timeout(_timeout);
    } catch (_) {
      return DnsResult(hostname: hostname, resolutionTimeMs: null);
    }
    return DnsResult(
      hostname: hostname,
      resolutionTimeMs: stopwatch.elapsedMicroseconds / 1000.0,
    );
  }

  Future<List<DnsResult>> measureMultipleDns() =>
      Future.wait([for (final host in hosts) measureDnsResolution(hostname: host)]);
}
