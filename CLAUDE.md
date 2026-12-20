# WiFi Vitals

Flutter app (Android + iOS) for measuring and visualizing WiFi signal quality. Provides a real-time dashboard with signal strength, latency, jitter, and packet loss — plus a heatmap feature for walking around a space and mapping WiFi coverage room by room.

## What the App Does

- **Dashboard** — Live WiFi metrics (RSSI, latency, jitter, packet loss) with history charts and a signal quality hero widget
- **Heatmap** — Indoor WiFi survey: walk around, the app counts steps and stores signal + position once per second, then colors the area within 3 m of the readings. Wall drawing, room labels, PNG export. No automatic position correction: the only one is closing the path at the end, when the user says they are back at the start. Multi-floor exists in the code but is switched off (`PlatformCapabilities.enableMultiFloor`). How it works: `POSITION_TRACKING.md`, keep it in step with the code
- **Diagnostics** — DNS resolution checks and network troubleshooting
- **About** — App version, changelog

## Tech Stack

- **Flutter 3.41+** / Dart 3.11+ — Android + iOS
- **Riverpod 2** — State management (flutter_riverpod, no code generation)
- **Freezed** — Immutable data models with code generation
- **sqflite** — Local SQLite database for heatmap sessions/points/walls/labels
- **sensors_plus** — Accelerometer (steps, how the phone is held), gyroscope (turns)
- **flutter_compass** — Compass heading for dead reckoning
- **dart_ping** — ICMP ping for latency/jitter (Android); HTTP latency fallback (iOS)
- **Platform channels** — Native Kotlin/Swift for WiFi info (RSSI, SSID, BSSID, frequency)

### CI
- The Flutter version is fixed in `.github/workflows/ci.yml`. Raise it together with Gradle, the Android plugin and Kotlin
- Every run keeps the debug APK (`debug-apk`) and pictures of the screens (`screens`) for 14 days

### iOS Platform Limitations
- **WiFi RSSI**: Estimated from normalized 0-1 signal via `NEHotspotNetwork` (flagged as `rssiEstimated`)
- **WiFi scanning**: Not available — channel congestion card hidden on iOS
- **Frequency/channel/band/link speed/WiFi standard**: Not available via iOS APIs
- **ICMP ping**: Restricted — uses HTTP-based latency measurement instead
- **Requires**: Apple Developer account with `com.apple.developer.networking.wifi-info` entitlement
- **See**: `APPLE_DEVELOPER_SETUP.md` for iOS provisioning guide

## Project Structure

```
lib/
  main.dart                          # Entry point
  app.dart                           # MaterialApp + routing
  core/
    theme/app_theme.dart             # Colors, text styles
    platform/platform_capabilities.dart  # Centralized iOS vs Android capability flags
    utils/signal_utils.dart          # RSSI→quality mapping, frequency→band/channel
  data/
    models/                          # WiFi info, ping result (freezed)
    services/                        # WiFi info service, ping service, DNS service
  features/
    dashboard/                       # Live metrics screen
    heatmap/                         # Heatmap survey feature
      data/
        heatmap_database.dart        # SQLite operations
        models/                      # HeatmapPoint, HeatmapSession, WallSegment, RoomLabel
        services/                    # IDW interpolation, position tracking, floor detection, drift correction
      presentation/
        heatmap_tab.dart             # Session list + FAB
        recording_screen.dart        # Active recording UI
        session_detail_screen.dart   # Heatmap viewer + wall/label editing
        step_calibration_sheet.dart  # Step length calibration
        widgets/                     # HeatmapPainter, PathPainter, FloorCardSelector
      providers/                     # Riverpod state (recording, sessions)
    diagnostics/                     # DNS/network diagnostics
    about/                           # About screen + changelog
  platform/
    wifi_platform_channel.dart       # Method channel to Kotlin (Android) / Swift (iOS)
```

## Workflow Rules

### Branching & Commits
- Before starting any feature or fix, create a feature branch from master
- Make meaningful commits during work with clear messages explaining what changed and why
- After feature is complete and verified, merge the branch into master

### Verification — Always Run After Changes
1. `flutter analyze` — fix all warnings and errors
2. `flutter test` — run tests; fix code if tests fail due to regression; only modify tests if the change was intended to affect what the test covers
3. `flutter build apk --debug` — Android build must succeed
4. `flutter build ios --debug --no-codesign` — iOS build must succeed (requires Xcode)

### Deployment
- **Android**: Deploy to Samsung A36 via wireless debugging: `flutter install -d adb-RZCY60NM7LT-1xaUZ3._adb-tls-connect._tcp`
- **iOS**: Deploy via Xcode or `flutter install -d <ios-device-id>` (requires signing with Apple Developer profile)
- Devices typically already connected; run `flutter devices` to verify

### Project Tracking
- This project is tracked in life_manager MCP as "WiFi Vitals" (id: `proj_40d97f05`)
- After completing a feature or significant change, update the life_manager project description to reflect the current state of the app

### Security
- Flag any potential security risks (command injection, data exposure, insecure storage, etc.)
- WiFi data (SSID, BSSID) can be sensitive — never log or expose it to external services
- SQLite database is local-only; never transmit heatmap data off-device without explicit user action (share/export)

## Design Language

- Primary blue: `#0099FF`
- Purple accent: `#7C4DFF`
- Dark text: `#1A1A2E`
- Background: `#F5F5F7`
- Cards: white, `borderRadius: 14`, subtle border (`#1A1A2E` @ 0.06 alpha)
- Signal colors: green `#00C853`, orange `#FF9100`, red `#FF5252`
- Font weights: w700 headers, w600 labels, w500 secondary
