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
    version: '1.1.0',
    date: '2026-12-21',
    changes: [
      'Heatmap: draw your rooms and tap where you stand to measure',
      'Heatmap: leads you from room to room and shows the weakest place',
      'Heatmap: as many floors as your home has',
      'Heatmap: colors fade where nothing was measured nearby',
      'Heatmap: places without WiFi are marked',
      'A WiFi without internet is shown as connected',
      'Packet loss is counted over 100 pings',
      'Correct names for WPA3 networks and WiFi standards',
      'Nothing is measured while the app is in the background',
      'Long network names and large text fit on the screen',
    ],
  ),
  ChangelogEntry(
    version: '1.0.2',
    date: '2026-03-29',
    changes: ['Better layout on tablets'],
  ),
  ChangelogEntry(
    version: '1.0.1',
    date: '2026-03-23',
    changes: [
      'Heatmap surveys: walk around and map your signal',
      'New app icon',
    ],
  ),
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
