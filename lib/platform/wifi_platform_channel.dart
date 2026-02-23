import 'package:flutter/services.dart';

class WifiPlatformChannel {
  static const _channel = MethodChannel('com.wifivitals/wifi_info');

  Future<Map<String, dynamic>?> getWifiInfo() async {
    try {
      final result =
          await _channel.invokeMapMethod<String, dynamic>('getWifiInfo');
      return result;
    } on PlatformException {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>?> scanWifiNetworks() async {
    try {
      final result = await _channel.invokeListMethod('scanWifiNetworks');
      return result
          ?.map((m) => Map<String, dynamic>.from(m as Map))
          .toList();
    } on PlatformException {
      return null;
    }
  }
}
