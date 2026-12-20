// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'wifi_info.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_$WifiInfoImpl _$$WifiInfoImplFromJson(Map<String, dynamic> json) =>
    _$WifiInfoImpl(
      ssid: json['ssid'] as String,
      bssid: json['bssid'] as String,
      rssi: (json['rssi'] as num).toInt(),
      rssiEstimated: json['rssiEstimated'] as bool? ?? false,
      frequency: (json['frequency'] as num?)?.toInt(),
      channel: (json['channel'] as num?)?.toInt(),
      linkSpeed: (json['linkSpeed'] as num?)?.toDouble(),
      security: json['security'] as String?,
      networkId: (json['networkId'] as num?)?.toInt(),
      txLinkSpeed: (json['txLinkSpeed'] as num?)?.toDouble(),
      rxLinkSpeed: (json['rxLinkSpeed'] as num?)?.toDouble(),
      maxTxLinkSpeed: (json['maxTxLinkSpeed'] as num?)?.toDouble(),
      maxRxLinkSpeed: (json['maxRxLinkSpeed'] as num?)?.toDouble(),
      wifiStandard: json['wifiStandard'] as String?,
      ipAddress: json['ipAddress'] as String?,
      hasInternet: json['hasInternet'] as bool? ?? true,
      inUse: json['inUse'] as bool? ?? true,
    );

Map<String, dynamic> _$$WifiInfoImplToJson(_$WifiInfoImpl instance) =>
    <String, dynamic>{
      'ssid': instance.ssid,
      'bssid': instance.bssid,
      'rssi': instance.rssi,
      'rssiEstimated': instance.rssiEstimated,
      'frequency': instance.frequency,
      'channel': instance.channel,
      'linkSpeed': instance.linkSpeed,
      'security': instance.security,
      'networkId': instance.networkId,
      'txLinkSpeed': instance.txLinkSpeed,
      'rxLinkSpeed': instance.rxLinkSpeed,
      'maxTxLinkSpeed': instance.maxTxLinkSpeed,
      'maxRxLinkSpeed': instance.maxRxLinkSpeed,
      'wifiStandard': instance.wifiStandard,
      'ipAddress': instance.ipAddress,
      'hasInternet': instance.hasInternet,
      'inUse': instance.inUse,
    };
