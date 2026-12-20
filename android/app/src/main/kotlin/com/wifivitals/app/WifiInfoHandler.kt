package com.wifivitals.app

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class WifiInfoHandler(private val context: Context) : MethodChannel.MethodCallHandler {
    private companion object {
        /** Android reports this value when there is no signal reading. */
        const val NO_SIGNAL_RSSI = -127
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getWifiInfo" -> {
                val wifiManager = context.applicationContext
                    .getSystemService(Context.WIFI_SERVICE) as WifiManager

                // The WiFi connection is looked up among all networks, not only
                // the one in use. When WiFi has no internet, Android sends the
                // traffic over mobile data but stays connected to the WiFi.
                val cm = context.applicationContext
                    .getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                val wifi = findWifi(cm)
                val info = wifiManager.connectionInfo

                if (!wifiManager.isWifiEnabled || wifi == null || info.rssi <= NO_SIGNAL_RSSI) {
                    result.success(null)
                    return
                }
                val hasInternet = wifi.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                val inUse = cm.getNetworkCapabilities(cm.activeNetwork)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true

                val rawSsid = info.ssid?.removeSurrounding("\"")
                // Use SSID if available; "<unknown ssid>" means permissions issue,
                // not disconnected — we still have WiFi transport active
                val ssid = if (rawSsid == "<unknown ssid>" || rawSsid.isNullOrEmpty()) "Unknown" else rawSsid

                // IP address from WifiInfo (returned as little-endian int)
                val ipInt = info.ipAddress
                val ipAddress = if (ipInt != 0) {
                    "${ipInt and 0xFF}.${(ipInt shr 8) and 0xFF}.${(ipInt shr 16) and 0xFF}.${(ipInt shr 24) and 0xFF}"
                } else null

                // The security is only known from the scan results
                val capabilities = (wifiManager.scanResults ?: emptyList())
                    .firstOrNull { it.BSSID == info.bssid }
                    ?.capabilities

                val map = hashMapOf<String, Any?>(
                    "ssid" to ssid,
                    "bssid" to info.bssid,
                    "rssi" to info.rssi,
                    "linkSpeed" to info.linkSpeed.toDouble(),
                    "frequency" to info.frequency,
                    "networkId" to info.networkId,
                    "ipAddress" to ipAddress,
                    "capabilities" to capabilities,
                    "hasInternet" to hasInternet,
                    "inUse" to inUse,
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    map["txLinkSpeed"] = info.txLinkSpeedMbps.toDouble()
                    map["rxLinkSpeed"] = info.rxLinkSpeedMbps.toDouble()
                    map["maxTxLinkSpeed"] = info.maxSupportedTxLinkSpeedMbps.toDouble()
                    map["maxRxLinkSpeed"] = info.maxSupportedRxLinkSpeedMbps.toDouble()
                    map["wifiStandard"] = info.wifiStandard
                }
                result.success(map)
            }
            "scanWifiNetworks" -> {
                val wifiManager = context.applicationContext
                    .getSystemService(Context.WIFI_SERVICE) as WifiManager

                // Trigger a scan (best-effort, Android throttles this heavily)
                @Suppress("DEPRECATION")
                wifiManager.startScan()

                val scanResults = wifiManager.scanResults ?: emptyList()
                val networks = scanResults.map { sr ->
                    hashMapOf<String, Any?>(
                        "ssid" to (sr.SSID ?: ""),
                        "bssid" to sr.BSSID,
                        "frequency" to sr.frequency,
                        "level" to sr.level,
                    )
                }
                result.success(networks)
            }
            else -> result.notImplemented()
        }
    }

    private fun findWifi(cm: ConnectivityManager): NetworkCapabilities? {
        @Suppress("DEPRECATION")
        return cm.allNetworks
            .mapNotNull { cm.getNetworkCapabilities(it) }
            .firstOrNull {
                it.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                    it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            }
    }
}
