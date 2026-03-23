import Foundation
import Flutter
import SystemConfiguration.CaptiveNetwork
import NetworkExtension
import Network

class WifiInfoHandler: NSObject, FlutterPlugin {
    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.wifivitals/wifi_info",
            binaryMessenger: registrar.messenger()
        )
        let instance = WifiInfoHandler()
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getWifiInfo":
            getWifiInfo(result: result)
        case "scanWifiNetworks":
            // WiFi scanning is not available to third-party iOS apps
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func getWifiInfo(result: @escaping FlutterResult) {
        #if targetEnvironment(simulator)
        // Simulator has no WiFi hardware — return mock data for testing
        let info: [String: Any?] = [
            "ssid": "SimulatorWiFi",
            "bssid": "00:11:22:33:44:55",
            "rssi": Int.random(in: -65 ... -45),
            "rssiEstimated": false,
            "security": "WPA2",
            "ipAddress": "192.168.1.100",
            "frequency": 5180,
            "channel": 36,
            "linkSpeed": nil,
            "networkId": nil,
            "txLinkSpeed": nil,
            "rxLinkSpeed": nil,
            "maxTxLinkSpeed": nil,
            "maxRxLinkSpeed": nil,
            "wifiStandard": nil,
        ]
        result(info)
        return
        #endif

        // Try NEHotspotNetwork first (iOS 14+) — may provide signal strength
        if #available(iOS 14.0, *) {
            NEHotspotNetwork.fetchCurrent { network in
                if let network = network {
                    var info: [String: Any?] = [
                        "ssid": network.ssid,
                        "bssid": network.bssid,
                        "security": network.isSecure ? "Secure" : "Open",
                        "ipAddress": self.getIPAddress(),
                    ]

                    // signalStrength is 0.0-1.0; convert to estimated dBm (-90 to -30)
                    let signal = network.signalStrength
                    if signal > 0 {
                        let estimatedRssi = Int(-90.0 + signal * 60.0)
                        info["rssi"] = estimatedRssi
                        info["rssiEstimated"] = true
                    } else {
                        // signalStrength not available — use fallback
                        info["rssi"] = -100
                        info["rssiEstimated"] = true
                    }

                    // Fields not available on iOS
                    info["frequency"] = nil
                    info["channel"] = nil
                    info["linkSpeed"] = nil
                    info["networkId"] = nil
                    info["txLinkSpeed"] = nil
                    info["rxLinkSpeed"] = nil
                    info["maxTxLinkSpeed"] = nil
                    info["maxRxLinkSpeed"] = nil
                    info["wifiStandard"] = nil

                    result(info)
                } else {
                    // NEHotspotNetwork returned nil — try CNCopy fallback
                    self.getWifiInfoLegacy(result: result)
                }
            }
        } else {
            // iOS < 14 — use legacy API
            getWifiInfoLegacy(result: result)
        }
    }

    /// Fallback using CNCopyCurrentNetworkInfo (no signal strength available).
    private func getWifiInfoLegacy(result: @escaping FlutterResult) {
        guard let interfaces = CNCopySupportedInterfaces() as? [String] else {
            result(nil)
            return
        }

        for interface in interfaces {
            guard let networkInfo = CNCopyCurrentNetworkInfo(interface as CFString) as? [String: Any] else {
                continue
            }

            let ssid = networkInfo[kCNNetworkInfoKeySSID as String] as? String ?? "Unknown"
            let bssid = networkInfo[kCNNetworkInfoKeyBSSID as String] as? String ?? "Unknown"

            let info: [String: Any?] = [
                "ssid": ssid,
                "bssid": bssid,
                "rssi": -100,  // No signal data via CNCopy
                "rssiEstimated": true,
                "security": nil,
                "ipAddress": getIPAddress(),
                "frequency": nil,
                "channel": nil,
                "linkSpeed": nil,
                "networkId": nil,
                "txLinkSpeed": nil,
                "rxLinkSpeed": nil,
                "maxTxLinkSpeed": nil,
                "maxRxLinkSpeed": nil,
                "wifiStandard": nil,
            ]
            result(info)
            return
        }

        // No WiFi connection found
        result(nil)
    }

    /// Get the device's WiFi IP address using getifaddrs.
    private func getIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?

        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return nil
        }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family

            if addrFamily == UInt8(AF_INET) {  // IPv4
                let name = String(cString: interface.ifa_name)
                if name == "en0" {  // WiFi interface
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil, 0,
                        NI_NUMERICHOST
                    )
                    address = String(cString: hostname)
                }
            }
            ptr = interface.ifa_next
        }
        return address
    }
}
