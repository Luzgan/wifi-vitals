---
layout: default
title: Privacy Policy
---

# Privacy Policy

**WiFi Vitals**
**Effective Date: March 9, 2026**

## Introduction

WiFi Vitals ("the App") is a mobile application for Android and iOS that measures and visualizes WiFi signal quality. This Privacy Policy explains what data the App accesses, how it is used, and how it is stored.

## Data Collection and Usage

### WiFi and Network Data

The App collects the following WiFi and network information solely for the purpose of measuring and displaying signal quality:

- WiFi network name (SSID) and access point identifier (BSSID)
- Signal strength (RSSI)
- Frequency, channel, band, and link speed (Android only)
- IP address
- Latency, jitter, and packet loss measurements
- DNS resolution timing (for google.com, cloudflare.com, amazon.com, and facebook.com)

This data is used exclusively to provide real-time WiFi quality metrics and diagnostics within the App.

### Sensor Data

The App accesses the following device sensors for its heatmap indoor survey feature:

- **Accelerometer** -- used for step detection during indoor mapping
- **Barometer** -- used for floor-level detection in multi-story buildings
- **Compass** -- used for heading and direction during dead-reckoning navigation

Sensor data is processed on-device in real time and is not stored beyond what is needed for heatmap recording sessions.

### Location Permission

The App requests location permission for the following reasons:

- **Android**: Required by the operating system to access WiFi network information (SSID, BSSID, signal data).
- **iOS**: Required to access WiFi network details via NEHotspotNetwork.

The App does not use GPS location data for tracking purposes and does not record or store your geographic location.

## Data Storage

All data collected by the App is stored locally on your device in a SQLite database. This includes heatmap sessions, measurement points, wall drawings, and room labels.

**No data is transmitted off your device unless you explicitly choose to export or share it** using the App's built-in export functionality (e.g., PNG heatmap export). When you do export data, it is shared only through the standard system share sheet, and you control the destination.

## Third-Party Services

The App does **not** use any of the following:

- Analytics or tracking services
- Advertising networks
- Cloud storage or remote databases
- User account systems or authentication services
- Crash reporting services
- Any other third-party data collection services

## Data Sharing

The App does not share, sell, rent, or transmit your data to any third parties. There are no servers, APIs, or external services that receive data from the App.

## Data Retention

All data remains on your device for as long as the App is installed. You can delete individual heatmap sessions within the App at any time. Uninstalling the App removes all associated data from your device.

## Children's Privacy

The App does not knowingly collect any personal information from children under the age of 13. The App does not require any personal information to function.

## Security

All data is stored locally on your device and is protected by your device's built-in security features (device encryption, screen lock, etc.). Since no data leaves your device, there is no risk of data interception during transmission.

## Your Rights

Since all data is stored locally on your device, you have full control over it at all times. You can:

- Delete individual heatmap sessions from within the App
- Clear all App data through your device's system settings
- Uninstall the App to remove all associated data

## Changes to This Policy

If this Privacy Policy is updated, the revised version will be made available alongside the App with an updated effective date. Continued use of the App after changes constitutes acceptance of the revised policy.

## Contact

If you have questions or concerns about this Privacy Policy, please contact the developer via the support email listed on the app's store page.
