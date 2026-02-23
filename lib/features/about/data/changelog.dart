class ChangelogEntry {
  final String version;
  final String date;
  final List<String> changes;

  const ChangelogEntry({
    required this.version,
    required this.date,
    required this.changes,
  });
}

/// Newest entry first.
const changelog = <ChangelogEntry>[
  ChangelogEntry(
    version: '1.0.0',
    date: '2026-02-22',
    changes: [
      'Initial release',
      'Real-time WiFi dashboard with signal, latency, jitter, Rx/Tx, packet loss',
      'Stability score with rolling history',
      'Tap-to-explain popups with range gauges',
      'Diagnostics screen with full connection details',
      'About screen with changelog and Ko-fi support',
      'WiFi Vitals branding with heart + WiFi pulse icon',
    ],
  ),
];
