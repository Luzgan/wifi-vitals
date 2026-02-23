class PingResult {
  final double? averageLatency;
  final double packetLoss;
  final double? jitter;

  const PingResult({
    required this.averageLatency,
    required this.packetLoss,
    required this.jitter,
  });
}
