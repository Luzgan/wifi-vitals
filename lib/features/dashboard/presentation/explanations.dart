import '../../../core/utils/metric_scales.dart';
import '../../../core/utils/signal_utils.dart';
import '../../../data/models/ping_result.dart';
import 'widgets/explanation_sheet.dart';

// The texts that open with a tap on a value.

const _notMeasured =
    'Your phone uses mobile data right now, so this isn\'t measured.';

ExplanationText _line(String text) => richLine([plain(text)]);

/// A sentence that begins with the measured value: "At 23 ms, ...".
ExplanationText _at(String value, String rest) =>
    richLine([plain('At '), highlight(value), plain(', $rest')]);

List<ExplanationItem> signalExplanation(
  int rssi, {
  bool estimated = false,
  int? frequency,
}) {
  final band = frequency == null ? null : frequencyToBand(frequency);
  return [
    richLine([
      plain('The closer to 0, the stronger the signal. Right next to the '
          'router you get about '),
      highlight('-30 dBm'),
      plain('. At '),
      highlight('-90 dBm'),
      plain(' your phone can barely hold the connection.'),
    ]),
    ExplanationGauge(rssi.toDouble(), signalScale),
    _at(
      '$rssi dBm',
      switch (rssiToQuality(rssi)) {
        SignalQuality.excellent => 'your signal is excellent. Moving closer '
            'to the router hardly makes a difference.',
        SignalQuality.good => 'your signal is good. It\'s strong enough for '
            'videos, calls and browsing.',
        SignalQuality.fair => 'your signal is fair. Browsing works, but '
            'videos and calls can stutter.',
        SignalQuality.poor => 'your signal is poor. Videos and calls will '
            'often stutter. Move closer to the router.',
        SignalQuality.veryWeak =>
          'you\'re almost out of range. Move closer to the router.',
      },
    ),
    if (estimated)
      _line('Your phone only gives a rough value, so this is an estimate.'),
    if (band == '5 GHz' || band == '6 GHz')
      richLine([
        plain('You\'re on '),
        highlight(band!),
        plain('. It\'s fast but doesn\'t reach far. In rooms far from the '
            'router, 2.4 GHz works better.'),
      ])
    else if (band == '2.4 GHz')
      richLine([
        plain('You\'re on '),
        highlight(band!),
        plain('. It reaches far but is slower. Close to the router, 5 GHz is '
            'faster.'),
      ]),
  ];
}

List<ExplanationItem> latencyExplanation(PingResult ping) {
  final latency = ping.averageLatency;
  return [
    _line('Latency is the time a message takes to a server on the internet '
        'and back. Lower is better.'),
    if (latency == null)
      _line(ping.sent == 0
          ? _notMeasured
          : 'The server didn\'t answer, so there\'s no value right now.')
    else ...[
      ExplanationGauge(latency, latencyScale),
      _at(
        '${latency.toStringAsFixed(0)} ms',
        switch (latency) {
          < 20 => 'games and video calls react right away.',
          < 50 => 'games and video calls run smoothly.',
          < 100 => 'websites, videos and calls work fine. Fast games can feel '
              'a bit slow.',
          _ => 'games react late, and in calls you may talk over each other. '
              'Move closer to the router. If that changes nothing, the delay '
              'is probably in your internet connection.',
        },
      ),
    ],
  ];
}

List<ExplanationItem> jitterExplanation(PingResult ping) {
  final jitter = ping.jitter;
  return [
    _line('Jitter shows how much the latency jumps up and down. Lower is '
        'better.'),
    if (jitter == null)
      _line(ping.sent == 0
          ? _notMeasured
          : 'Too few answers came back to tell right now.')
    else ...[
      ExplanationGauge(jitter, jitterScale),
      _at(
        '${jitter.toStringAsFixed(1)} ms',
        switch (jitter) {
          < 5 => 'the sound in calls stays clear.',
          < 15 => 'calls and games still run smoothly.',
          < 30 => 'calls can stutter now and then.',
          _ => 'calls get choppy and games lag. Often the reason is other WiFi '
              'networks nearby, or many devices on yours.',
        },
      ),
    ],
  ];
}

List<ExplanationItem> packetLossExplanation(double? percent, PingResult ping) =>
    [
      _line('The app keeps sending tiny test messages. This shows how many '
          'got no answer in the last minute or two. You notice even a few '
          'percent.'),
      if (percent == null)
        _line(ping.sent == 0
            ? _notMeasured
            : 'The first value comes after about half a minute.')
      else ...[
        ExplanationGauge(percent, packetLossScale),
        if (percent <= 0)
          _line('All of them got an answer.')
        else if (percent >= 100)
          _line('None of them got an answer. If websites still open, this '
              'network blocks the test messages. Some offices and hotels do '
              'that.')
        else
          _at(
            '${percent.toStringAsFixed(0)}%',
            switch (percent) {
              < 2 => 'you\'ll hardly notice it.',
              < 5 => 'video calls and games can stutter.',
              _ => 'calls and games stutter, and websites load slowly. Move '
                  'closer to the router. If that doesn\'t help, restart it.',
            },
          ),
      ],
    ];

const _noSpeed = 'Your phone doesn\'t give this speed right now.';

/// Phones slow down the WiFi while there is little to do, so a slow
/// connection next to the router is no reason to move.
String _whySlow(int rssi) =>
    switch (rssiToQuality(rssi)) {
      SignalQuality.excellent ||
      SignalQuality.good =>
        'With a signal this strong, your phone is probably just saving power.',
      _ => 'Move closer to the router.',
    };

/// 216.5 becomes 220, because half is only a rough guess.
String _rounded(double speed) =>
    '${speed < 100 ? speed.round() : (speed / 10).round() * 10}';

List<ExplanationItem> receiveExplanation(double? speed, {required int rssi}) =>
    [
      _line('This is how fast your phone can get data from the router right '
          'now. Your internet may be slower.'),
      if (speed == null)
        _line(_noSpeed)
      else ...[
        ExplanationGauge(speed, receiveScale),
        richLine([
          plain('WiFi needs a lot of that speed for itself, so a download gets '
              'about half, around '),
          highlight('${_rounded(speed / 2)} Mbps'),
          plain('. '),
          plain(switch (speed) {
            >= 300 => 'That\'s plenty for 4K videos and large downloads.',
            >= 100 => 'That\'s enough for 4K videos. Large downloads take a '
                'bit longer.',
            >= 50 => 'That\'s enough for videos. Large downloads take a while.',
            _ => 'That\'s slow. ${_whySlow(rssi)}',
          }),
        ]),
      ],
    ];

List<ExplanationItem> sendExplanation(double? speed, {required int rssi}) => [
      _line('This is how fast your phone can send data to the router right '
          'now. It\'s often slower than receiving, because a phone sends with '
          'less power than a router. Your internet may be slower too.'),
      if (speed == null)
        _line(_noSpeed)
      else ...[
        ExplanationGauge(speed, sendScale),
        _at(
          '${speed.toStringAsFixed(0)} Mbps',
          switch (speed) {
            >= 100 => 'your WiFi is fast enough to upload photos and backups '
                'quickly.',
            >= 50 => 'your WiFi is fast enough for video calls and most '
                'uploads.',
            >= 25 => 'your WiFi is fast enough for video calls. Large uploads '
                'take a while.',
            _ => 'sending is slow. ${_whySlow(rssi)}',
          },
        ),
      ],
    ];

/// [rssi] and [latency] are null when they are not known.
List<ExplanationItem> stabilityExplanation(
  double score, {
  int? rssi,
  double? latency,
}) {
  final isWeak = rssi != null && rssi < -70;
  final isSlow = latency != null && latency >= 100;
  return [
    _line('Stability shows how steady your signal and your latency are. When '
        'they keep jumping, calls and games stutter.'),
    ExplanationGauge(score, stabilityScale),
    _at(
      '${score.toStringAsFixed(0)}/100',
      switch (score) {
        >= 80 => 'your connection is steady.',
        >= 60 => 'your connection is mostly steady, with a jump now and then.',
        >= 40 => 'your signal or your latency keeps jumping. A place with '
            'fewer walls to the router may help.',
        _ => 'your connection keeps changing. That happens while you walk '
            'around, near a running microwave, or with many devices on the '
            'WiFi.',
      },
    ),
    if (score >= 60 && (isWeak || isSlow))
      richLine([
        plain('Your '),
        if (isWeak) ...[
          plain('signal is weak ('),
          highlight('$rssi dBm'),
          plain(')'),
        ],
        if (isWeak && isSlow) plain(' and your '),
        if (isSlow) ...[
          plain('latency is high ('),
          highlight('${latency.toStringAsFixed(0)} ms'),
          plain(')'),
        ],
        plain(', so your connection can still feel slow. This score only shows '
            'how steady it is.'),
      ]),
  ];
}

List<ExplanationItem> bandExplanation(int? frequency) =>
    switch (frequency == null ? null : frequencyToBand(frequency)) {
      '2.4 GHz' => [
          _line('2.4 GHz reaches far and gets through walls best. It\'s also '
              'the slowest, and your neighbors\' networks often crowd it.'),
          _line('Good for rooms far from the router.'),
        ],
      '5 GHz' => [
          _line('5 GHz is faster than 2.4 GHz and less crowded, but walls '
              'weaken it more.'),
          _line('Good for videos and games near the router.'),
        ],
      '6 GHz' => [
          _line('6 GHz is the newest and fastest, and hardly any other '
              'network uses it. It has the shortest reach.'),
          _line('Good in the same room as the router.'),
        ],
      _ => [_line('Your phone doesn\'t say which band the WiFi uses.')],
    };
