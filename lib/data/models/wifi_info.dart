import 'package:freezed_annotation/freezed_annotation.dart';

part 'wifi_info.freezed.dart';
part 'wifi_info.g.dart';

@freezed
abstract class WifiInfo with _$WifiInfo {
  const factory WifiInfo({
    required String ssid,
    required String bssid,
    required int rssi,
    @Default(false) bool rssiEstimated,
    int? frequency,
    int? channel,
    double? linkSpeed,
    String? security,
    int? networkId,
    double? txLinkSpeed,
    double? rxLinkSpeed,
    double? maxTxLinkSpeed,
    double? maxRxLinkSpeed,
    String? wifiStandard,
    String? ipAddress,

    /// False when the WiFi is connected but Android found no internet on it.
    @Default(true) bool hasInternet,

    /// False when the phone is connected to the WiFi but sends its traffic over
    /// mobile data.
    @Default(true) bool inUse,
  }) = _WifiInfo;

  factory WifiInfo.fromJson(Map<String, dynamic> json) =>
      _$WifiInfoFromJson(json);
}
