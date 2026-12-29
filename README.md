# WiFi Vitals

A Flutter app for Android that measures a WiFi connection, explains the numbers and draws a map of the signal in a home. It also builds for iPhone, but Apple gives apps no signal strength, so the signal rating and the surveys do not work there.

## What It Does

**Dashboard** — live metrics refreshing every 3 seconds:
- Signal strength (RSSI in dBm) with 10-reading history chart
- Latency and jitter (3 ICMP pings to 8.8.8.8 per round), packet loss over the last 100 pings
- Connection stability score (0–100, derived from signal + latency variance)
- TX/RX link speeds (PHY-layer rates reported by the chipset)

Every metric card is tappable — shows a rich explanation popup with highlighted values and a horizontal range gauge showing where your current reading falls, from Poor to Excellent (stability goes from Very jumpy to Steady).

**Maps** — the signal at home, room by room:
- Make a map once: a name, and rooms added with the + at every free wall, on as many floors as needed
- Start a survey from the map as often as you like, for example before and after moving the router. The map keeps all of them
- The app leads from room to room: stand somewhere, tap that place on the plan, wait 6 seconds. Measure as many places in a room as you like, and go on when you want
- Mark where the router stands, or several of them. A new survey remembers it, and every older one keeps its own
- Colors spread from the measured places and fade out where nothing was measured nearby. Walls make a reading say less about the other side
- At the end it names the weakest place and the rooms without a reading
- How it works, step by step: [HEATMAP.md](HEATMAP.md)

**Diagnostics** — deeper network details:
- SSID, BSSID, security protocol, WiFi standard (802.11n/ac/ax)
- Channel, frequency, band (2.4 / 5 / 6 GHz)
- Channel congestion (count of nearby networks on overlapping channels)
- DNS resolution latency (google.com, cloudflare.com, amazon.com)

**About** — app info and support, behind the (i) at the top:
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
    │  Maps · Dashboard · Diagnostics
```

### Native layer

`WifiInfoHandler.kt` bridges Android's `WifiManager` and `ConnectivityManager` to Flutter via a `MethodChannel`. Two methods:

- **`getWifiInfo`** — returns RSSI, SSID, BSSID, frequency, channel, link speeds (TX/RX on Android 11+), WiFi standard, IP address, security protocol. Uses `ConnectivityManager` + `NetworkCapabilities.TRANSPORT_WIFI` for connection detection (more reliable than `networkId == -1` on Android 12+).
- **`scanWifiNetworks`** — triggers a WiFi scan and returns nearby access points for congestion analysis. Rate-limited by Android to 4 scans per 2 minutes.

### Services

| Service | What it does |
|---|---|
| `WifiInfoService` | Wraps the platform channel and turns raw Android values into names. Also counts the nearby networks whose channel overlaps (less than 22 MHz apart on 2.4 GHz, the same channel on 5 and 6 GHz). |
| `PingService` | ICMP ping via `dart_ping`. Returns the average latency, the jitter (average difference between consecutive answers) and how many pings were answered. |
| `DnsService` | Measures how long `InternetAddress.lookup()` takes. A failed lookup has no time. |

### State management

Riverpod 2. One loop measures everything on the Dashboard and in Diagnostics:

```
liveTickProvider (LiveMeasurement, one round every 3 s)
  ├─ WiFi reading, then 3 pings
  ├─ packet loss over the last 100 pings
  └─ MetricHistory: the last 10 rounds of every metric, and the stability score
```

Every round adds exactly one value to each history list, also when nothing could be measured, so all charts show the same moments. The loop rests while the app is hidden and while a survey is open. Pings are skipped when the phone uses mobile data instead of the WiFi.

Channel congestion follows the same rounds but scans at most once in 30 seconds.

### Data models

Built with Freezed for immutability:
- `WifiInfo` — signal, network identity, link speeds, WiFi standard, IP address, security
- `PingResult` — latency, jitter, pings sent and answered (a plain class)

## Stability Score

A 0–100 metric measuring how *consistent* the connection is (not how *good* it is):

```
Signal sub-score:  100 × (1 - stddev / 10 dBm)   clamped to [0, 100]
Latency sub-score: 100 × (1 - stddev / 30 ms)     clamped to [0, 100]

Final = signal × 0.40 + latency × 0.60
```

Uses absolute standard deviation, not coefficient of variation. CV was rejected because latency bouncing 10→40 ms gives CV of 0.68 (score 0), which is disproportionate — that variance is moderate, not catastrophic. Absolute stddev with a 30 ms threshold scores it around 70, which matches real-world perception.

A slow connection can be perfectly steady. So the scale says how steady it is (Very jumpy, Jumpy, Mostly steady, Steady), and with a weak signal or a high latency the popup adds that the connection can still feel slow.

Requires 3 ticks of data. During collection, shows a progress indicator with filling dots.

## Explanation Popups

Tapping any metric card opens a bottom sheet with:
- **Rich text** — dynamic values (e.g. "23 ms", "5 GHz") highlighted in bold blue for quick scanning
- **Range gauge** — horizontal bar with equally wide colored zones and a triangle marker at the current value

The content model uses a sealed class (`ExplanationItem`) with two variants: `ExplanationText` (rich `TextSpan` list) and `ExplanationGauge` (value + zones rendered via `CustomPaint`). The texts are in `explanations.dart`. The scales are in `metric_scales.dart`, one per metric, and color the cards, the gauges and the rows in Diagnostics.

## UI Details

- Material 3 with Inter font, plain blue as the main color
- Three sections in a bar at the bottom: Maps, Dashboard and Diagnostics. A swipe changes them too. The app opens with the Dashboard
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
| `INTERNET` | Ping, DNS lookups |

## Dependencies

| Package | Purpose |
|---|---|
| `flutter_riverpod` | State management |
| `dart_ping` | ICMP latency measurement |
| `freezed` | Immutable data models |
| `sqflite` | Maps and surveys on the phone |
| `permission_handler` | Runtime permission requests |
| `package_info_plus` | App version display |
| `url_launcher` | Ko-fi link in About screen |

## Testing

```bash
flutter test
```

The survey tests make a map, add rooms and measure on the real screen, and store into a real SQLite database. `test/extremes_test.dart` shows every screen with very long names, 40 maps, 9 floors, 30 rooms, a small phone, large text and a phone on its side. The screen tests store pictures in `build/screens`.

GitHub Actions runs the analyzer, the tests and both builds on every push, with the Flutter version set in `.github/workflows/ci.yml`. Each run keeps the debug APK and the pictures for 14 days. A tag like `v1.1.0` builds the signed bundle and uploads it to Google Play as a draft for internal testing.
