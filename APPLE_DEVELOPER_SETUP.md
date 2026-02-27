# Apple Developer Account Setup for WiFi Vitals iOS

This guide walks you through setting up everything needed to build and run WiFi Vitals on an iOS device.

## 1. Enroll in Apple Developer Program

1. Go to [developer.apple.com/programs](https://developer.apple.com/programs/)
2. Click **Enroll** and sign in with your Apple ID
3. Choose **Individual** enrollment ($99/year)
4. Complete payment and wait for approval (usually instant, sometimes 24-48h)

> **Why paid?** The free tier cannot create provisioning profiles with custom entitlements. WiFi Vitals needs the `com.apple.developer.networking.wifi-info` entitlement to read SSID/BSSID, which requires a paid account.

## 2. Register Your iOS Device

1. Connect your iPhone/iPad to your Mac via USB
2. Open **Xcode** → **Window** → **Devices and Simulators**
3. Select your device — copy the **Identifier (UDID)**
4. Go to [developer.apple.com/account/resources/devices](https://developer.apple.com/account/resources/devices/list)
5. Click **+**, enter a name and paste the UDID, then **Register**

## 3. Create an App ID

1. Go to [developer.apple.com/account/resources/identifiers](https://developer.apple.com/account/resources/identifiers/list)
2. Click **+** → **App IDs** → **App**
3. Fill in:
   - **Description**: WiFi Vitals
   - **Bundle ID**: Explicit → `com.wifivitals.app`
4. Under **Capabilities**, enable:
   - ✅ **Access WiFi Information** (this adds the `com.apple.developer.networking.wifi-info` entitlement)
5. Click **Continue** → **Register**

## 4. Create a Development Provisioning Profile

1. Go to [developer.apple.com/account/resources/profiles](https://developer.apple.com/account/resources/profiles/list)
2. Click **+** → **iOS App Development**
3. Select the **WiFi Vitals** App ID (`com.wifivitals.app`)
4. Select your **Development Certificate** (create one if needed — Xcode can do this automatically)
5. Select your **registered device**
6. Name it "WiFi Vitals Dev" and **Generate**
7. Download the `.mobileprovision` file

## 5. Configure Xcode Signing

### Option A: Automatic Signing (Recommended)

1. Open `ios/Runner.xcworkspace` in Xcode
2. Select the **Runner** target → **Signing & Capabilities** tab
3. Check **Automatically manage signing**
4. Select your **Team** (your Apple Developer account)
5. Xcode will resolve the signing automatically

### Option B: Manual Signing

1. Open `ios/Runner.xcworkspace` in Xcode
2. Select the **Runner** target → **Signing & Capabilities** tab
3. Uncheck **Automatically manage signing**
4. Under **Debug**, select:
   - **Provisioning Profile**: WiFi Vitals Dev
   - **Signing Certificate**: Your development certificate
5. Repeat for **Release** if needed

## 6. Add WiFi Entitlement in Xcode

This should already be configured by the Flutter project, but verify:

1. In Xcode, select **Runner** target → **Signing & Capabilities**
2. Click **+ Capability** → search for **Access WiFi Information**
3. Ensure it appears in the capabilities list

This adds to `Runner.entitlements`:
```xml
<key>com.apple.developer.networking.wifi-info</key>
<true/>
```

## 7. Build and Deploy

From the project root:

```bash
# Build for iOS device
flutter build ios --debug

# Install on connected device
flutter install -d <your-device-id>
```

Or use Xcode: **Product** → **Run** with your device selected.

## Troubleshooting

| Issue | Solution |
|-------|----------|
| "No signing certificate" | Open Xcode, go to Preferences → Accounts → your Apple ID → Manage Certificates → **+** to create |
| "Device not registered" | Add UDID at developer.apple.com → Devices, regenerate provisioning profile |
| "Provisioning profile doesn't include entitlement" | Ensure App ID has "Access WiFi Information" capability enabled, regenerate profile |
| WiFi info returns nil | Verify entitlement is in Runner.entitlements AND provisioning profile includes it. Also ensure Location permission is granted at runtime |
| "Untrusted Developer" on device | On iPhone: Settings → General → VPN & Device Management → tap your certificate → Trust |
