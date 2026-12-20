/// Result of a few pings sent one after another.
class PingResult {
  /// Average time of the answers in ms. Null when nothing answered.
  final double? averageLatency;

  /// Average difference between one answer and the next, in ms.
  final double? jitter;

  /// How many pings were sent, and how many of them got an answer.
  final int sent;
  final int received;

  const PingResult({
    required this.averageLatency,
    required this.jitter,
    required this.sent,
    required this.received,
  });

  /// Pings that all got no answer.
  const PingResult.noAnswer(this.sent)
      : averageLatency = null,
        jitter = null,
        received = 0;

  /// No ping was sent.
  static const notMeasured = PingResult.noAnswer(0);

  int get lost => sent - received;
}
