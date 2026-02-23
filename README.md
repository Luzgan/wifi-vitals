# WiFi Vitals

A Flutter Android app for real-time WiFi signal measurement and diagnostics. Built for hands-on network troubleshooting — walk around your space, watch metrics update live, and understand exactly what your WiFi is doing.

## What It Does

**Dashboard** — live metrics refreshing every 3 seconds:
- Signal strength (RSSI in dBm) with 10-reading history chart
- Latency, jitter, and packet loss (ICMP ping to 8.8.8.8)
- Connection stability score (0–100, derived from signal + latency variance)
- TX/RX link speeds (PHY-layer rates reported by the chipset)

Every metric card is tappable — shows a rich explanation popup with highlighted values and a horizontal range gauge showing where your current reading falls within Excellent/Good/Fair/Poor zones.

**Diagnostics** — deeper network details:
- SSID, BSSID, security protocol, WiFi standard (802.11n/ac/ax)
- Channel, frequency, band (2.4 / 5 / 6 GHz)
- Channel congestion (count of nearby networks on overlapping channels)
- DNS resolution latency (google.com, cloudflare.com, amazon.com)

**About** — app info and support:
- Version display (read from build config at runtime)
- Changelog with version history (newest first, shown in a bottom sheet)
- Project description
- Ko-fi support button

## Architecture

```
Android Native (Kotlin)
    │  MethodChannel
    ▼
Platform Bridge (Dart)
    │
    ▼
Services Layer
    │  WifiInfoService · PingService · DnsService
    │
    ▼
Riverpod Providers
    │  Live tick (3s) → history buffers (10 items) → computed scores
    │
    ▼
Widget Layer
    │  Dashboard · Diagnostics · About
```

### Native layer

`WifiInfoHandler.kt` bridges Android's `WifiManager` and `ConnectivityManager` to Flutter via a `MethodChannel`. Two methods:

- **`getWifiInfo`** — returns RSSI, SSID, BSSID, frequency, channel, link speeds (TX/RX on Android 11+), WiFi standard, IP address, security protocol. Uses `ConnectivityManager` + `NetworkCapabilities.TRANSPORT_WIFI` for connection detection (more reliable than `networkId == -1` on Android 12+).
- **`scanWifiNetworks`** — triggers a WiFi scan and returns nearby access points for congestion analysis. Rate-limited by Android to 4 scans per 2 minutes.

### Services

| Service | What it does |
|---|---|
| `WifiInfoService` | Wraps the platform channel. Also computes channel congestion by counting nearby APs on same/overlapping channels (±2 for 2.4 GHz, exact match for 5/6 GHz). |
| `PingService` | ICMP ping via `dart_ping`. Returns average latency, packet loss %, and jitter (mean absolute deviation between consecutive pings). |
| `DnsService` | Measures `InternetAddress.lookup()` duration for DNS latency. |

### State management

Riverpod with a single **combined tick** as the heartbeat:

```
_liveTickProvider (StreamProvider, 3s interval)
  └─ Future.wait([wifiInfo, ping])
      ├─ liveWifiInfoProvider
      ├─ livePingProvider
      └─ History providers (signal, latency, jitter, rx, tx, packetLoss)
            └─ stabilityScoreProvider (computed from signal + latency history)
                └─ stabilityHistoryProvider
```

All history providers use a 10-item sliding window (`MetricHistoryNotifier`). The stability history listens to `signalHistoryProvider` to stay synchronized with other metric charts — it pushes a value on every tick, even `null` during the initial 3-tick collection period.

Channel congestion piggybacks on the same tick but is rate-limited to one scan per 30 seconds.

### Data models

Built with Freezed for immutability:
- `WifiInfo` — signal, network identity, link speeds, WiFi standard, IP address, security
- `PingResult` — latency, packet loss, jitter

## Stability Score

A 0–100 metric measuring how *consistent* the connection is (not how *good* it is):

```
Signal sub-score:  100 × (1 - stddev / 10 dBm)   clamped to [0, 100]
Latency sub-score: 100 × (1 - stddev / 30 ms)     clamped to [0, 100]

Final = signal × 0.40 + latency × 0.60
```

Uses absolute standard deviation, not coefficient of variation. CV was rejected because latency bouncing 10→40 ms gives CV of 0.68 (score 0), which is disproportionate — that variance is moderate, not catastrophic. Absolute stddev with a 30 ms threshold scores it around 70, which matches real-world perception.

The explanation text is context-aware: a high stability score with weak signal or high latency explicitly notes that "stable doesn't mean good."

Requires 3 ticks of data. During collection, shows a progress indicator with filling dots.

## Explanation Popups

Tapping any metric card opens a bottom sheet with:
- **Rich text** — dynamic values (e.g. "23 ms", "5 GHz") highlighted in bold blue for quick scanning
- **Range gauge** — horizontal bar with colored zones (Excellent/Good/Fair/Poor) and a triangle marker at the current value

The content model uses a sealed class (`ExplanationItem`) with two variants: `ExplanationText` (rich `TextSpan` list) and `ExplanationGauge` (value + zones rendered via `CustomPaint`). Each metric defines its own gauge zones matching the color thresholds used in the dashboard tiles.

## UI Details

- Material 3 with Inter font, blue-purple accent gradient
- Three tabs: Dashboard, Diagnostics, and About (PageView with sliding indicator)
- `IntrinsicHeight` on all metric tile rows for consistent card heights
- Mini bar charts auto-scale to the current data range (data-relative, not fixed)
- 2-tick grace period before showing "WiFi disconnected" (avoids flash on slow first poll)
- Loading screen on app start until first data arrives

## Build & Deploy

```bash
# Build
flutter build apk --debug

# Install via ADB
adb install -r build/app/outputs/flutter-apk/app-debug.apk

# Read logs
adb logcat -d | grep 'flutter.*SPEED'
```

Target device: Samsung Galaxy A36, Android 16 (API 36). Samsung Auto Blocker must be disabled for sideloading.

## Permissions

| Permission | Why |
|---|---|
| `ACCESS_WIFI_STATE` | Read WiFi info (RSSI, SSID, link speed) |
| `CHANGE_WIFI_STATE` | Trigger WiFi scans for congestion |
| `ACCESS_FINE_LOCATION` | Required on Android 10+ to read SSID/BSSID |
| `NEARBY_WIFI_DEVICES` | Required on Android 13+ for WiFi scanning |
| `INTERNET` | Ping, DNS lookups |

## Dependencies

| Package | Purpose |
|---|---|
| `flutter_riverpod` | State management |
| `dart_ping` | ICMP latency measurement |
| `network_info_plus` | WiFi info supplement |
| `freezed` | Immutable data models |
| `fl_chart` | Metric history bar charts |
| `permission_handler` | Runtime permission requests |
| `package_info_plus` | App version display |
| `url_launcher` | Ko-fi link in About screen |

## Testing

```bash
flutter test
```

Tests cover stability score computation (23 cases including threshold boundaries, blending weights, edge cases, and the CV→stddev migration rationale).
