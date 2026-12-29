# WiFi Vitals

Flutter app (Android + iOS) for measuring and visualizing WiFi signal quality. Provides a real-time dashboard with signal strength, latency, jitter, and packet loss — plus maps: add the rooms of a home once, measure in them as often as needed, see the signal room by room.

## What the App Does

Three sections in the bar at the bottom: Maps, Dashboard, Diagnostics. The app opens with the Dashboard, in the middle.

- **Dashboard** — Live WiFi metrics (RSSI, latency, jitter, packet loss) with history charts and a signal quality hero widget
- **Maps** — A map has a name, floors and rooms and is kept. Rooms are added with the + at every free wall. Every survey starts from a map and belongs to it: tap the place you stand on, the app measures there for 6 seconds. A panel leads from room to room, but only the user decides when to go on. Routers can be placed on the plan and are kept with each survey. Colors spread from the readings and fade out where nothing was measured nearby. No sensors: counting steps was removed in 1.1, because steps at home are not equal. How it works: `HEATMAP.md`, keep it in step with the code
- **Diagnostics** — DNS resolution checks and network troubleshooting
- **About** — App version, changelog, behind the (i) at the top

## Tech Stack

- **Flutter 3.50** / Dart 3.11+ — Android + iOS
- **Riverpod 2** — State management (flutter_riverpod, no code generation)
- **Freezed** — Immutable data models with code generation
- **sqflite** — Local SQLite database for maps (floors, rooms) and their surveys (readings, routers)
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
  app.dart                           # MaterialApp, the bar at the bottom
  core/
    theme/app_theme.dart             # Colors, text styles
    platform/platform_capabilities.dart  # Centralized iOS vs Android capability flags
    utils/signal_utils.dart          # RSSI→quality mapping, frequency→band/channel
    utils/metric_scales.dart         # How good a value is, one scale per metric for cards, popups and Diagnostics
  data/
    models/                          # WiFi info, ping result (freezed)
    services/                        # WiFi info service, ping service, DNS service
  features/
    dashboard/                       # Live metrics screen, its popup texts are in explanations.dart
    heatmap/                         # Maps and surveys
      data/
        heatmap_database.dart        # SQLite operations
        models/                      # SurveyMap, SurveyFloor, Room, HeatmapSession (a survey), HeatmapPoint, RouterSpot (old: WallSegment, RoomLabel)
        services/                    # Walls and joined rooms, spreading the signal, measuring a place, what comes next, where a room fits
      presentation/
        maps_tab.dart                # All maps, "New map"
        map_screen.dart              # One map: its rooms and its surveys, "New survey"
        plan_screen.dart             # Zoom, floors and layout, shared by the next two
        rooms_screen.dart            # Adding and changing rooms
        survey_screen.dart           # Measuring, guidance, result
        router_placing.dart          # Placing routers in a survey
        widgets/                     # Zoomable view, painters, small pictures, panel, dialogs, list of floors
      providers/                     # Maps and their surveys, SurveyController (one open plan)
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
2. `flutter test` — run tests (a new screen or state also gets a case in `test/extremes_test.dart`); fix code if tests fail due to regression; only modify tests if the change was intended to affect what the test covers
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
- SQLite database is local-only; never transmit heatmap data off-device without explicit user action

## Design Language

- Primary blue: `#0099FF`. App name, icon and buttons: `#007ACC`, plain, no gradients
- Purple accent: `#7C4DFF`
- Dark text: `#1A1A2E`
- Background: `#F5F5F7`
- Cards: white, `borderRadius: 14`, subtle border (`#1A1A2E` @ 0.06 alpha)
- Signal colors: green `#00C853`, orange `#FF9100`, red `#FF5252`
- Font weights: w700 headers, w600 labels, w500 secondary
