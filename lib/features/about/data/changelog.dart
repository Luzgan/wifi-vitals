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
    version: '1.1.1',
    date: '2026-12-29',
    changes: ['The app name and the icon are plain blue'],
  ),
  ChangelogEntry(
    version: '1.1.0',
    date: '2026-12-22',
    changes: [
      'Maps: add your rooms once and measure in them as often as you like',
      'Maps: tap where you stand, on as many floors as your home has',
      'Maps: the app takes you from room to room and shows the weakest spot',
      'Maps: colors fade where nothing was measured nearby',
      'Maps: mark where your router stands, or all of them',
      'Maps: your old surveys are here too, each as a map of its own',
      'New bar at the bottom, with the dashboard in the middle',
      'WiFi without internet no longer shows as disconnected',
      'Packet loss counts the last 100 pings',
      'Correct names for WPA3 networks and WiFi standards',
      'The app stops measuring in the background',
      'Long network names and large text fit on the screen',
      'Shorter explanations in plain words',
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
