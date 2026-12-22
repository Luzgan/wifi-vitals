// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'wifi_info.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

T _$identity<T>(T value) => value;

final _privateConstructorUsedError = UnsupportedError(
  'It seems like you constructed your class using `MyClass._()`. This constructor is only meant to be used by freezed and you are not supposed to need it nor use it.\nPlease check the documentation here for more information: https://github.com/rrousselGit/freezed#adding-getters-and-methods-to-our-models',
);

WifiInfo _$WifiInfoFromJson(Map<String, dynamic> json) {
  return _WifiInfo.fromJson(json);
}

/// @nodoc
mixin _$WifiInfo {
  String get ssid => throw _privateConstructorUsedError;
  String get bssid => throw _privateConstructorUsedError;
  int get rssi => throw _privateConstructorUsedError;
  bool get rssiEstimated => throw _privateConstructorUsedError;
  int? get frequency => throw _privateConstructorUsedError;
  int? get channel => throw _privateConstructorUsedError;
  double? get linkSpeed => throw _privateConstructorUsedError;
  String? get security => throw _privateConstructorUsedError;
  int? get networkId => throw _privateConstructorUsedError;
  double? get txLinkSpeed => throw _privateConstructorUsedError;
  double? get rxLinkSpeed => throw _privateConstructorUsedError;
  double? get maxTxLinkSpeed => throw _privateConstructorUsedError;
  double? get maxRxLinkSpeed => throw _privateConstructorUsedError;
  String? get wifiStandard => throw _privateConstructorUsedError;
  String? get ipAddress => throw _privateConstructorUsedError;

  /// False when the WiFi is connected but Android found no internet on it.
  bool get hasInternet => throw _privateConstructorUsedError;

  /// False when the phone is connected to the WiFi but sends its traffic over
  /// mobile data.
  bool get inUse => throw _privateConstructorUsedError;

  /// Serializes this WifiInfo to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of WifiInfo
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $WifiInfoCopyWith<WifiInfo> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $WifiInfoCopyWith<$Res> {
  factory $WifiInfoCopyWith(WifiInfo value, $Res Function(WifiInfo) then) =
      _$WifiInfoCopyWithImpl<$Res, WifiInfo>;
  @useResult
  $Res call({
    String ssid,
    String bssid,
    int rssi,
    bool rssiEstimated,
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
    bool hasInternet,
    bool inUse,
  });
}

/// @nodoc
class _$WifiInfoCopyWithImpl<$Res, $Val extends WifiInfo>
    implements $WifiInfoCopyWith<$Res> {
  _$WifiInfoCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of WifiInfo
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? ssid = null,
    Object? bssid = null,
    Object? rssi = null,
    Object? rssiEstimated = null,
    Object? frequency = freezed,
    Object? channel = freezed,
    Object? linkSpeed = freezed,
    Object? security = freezed,
    Object? networkId = freezed,
    Object? txLinkSpeed = freezed,
    Object? rxLinkSpeed = freezed,
    Object? maxTxLinkSpeed = freezed,
    Object? maxRxLinkSpeed = freezed,
    Object? wifiStandard = freezed,
    Object? ipAddress = freezed,
    Object? hasInternet = null,
    Object? inUse = null,
  }) {
    return _then(
      _value.copyWith(
            ssid: null == ssid
                ? _value.ssid
                : ssid // ignore: cast_nullable_to_non_nullable
                      as String,
            bssid: null == bssid
                ? _value.bssid
                : bssid // ignore: cast_nullable_to_non_nullable
                      as String,
            rssi: null == rssi
                ? _value.rssi
                : rssi // ignore: cast_nullable_to_non_nullable
                      as int,
            rssiEstimated: null == rssiEstimated
                ? _value.rssiEstimated
                : rssiEstimated // ignore: cast_nullable_to_non_nullable
                      as bool,
            frequency: freezed == frequency
                ? _value.frequency
                : frequency // ignore: cast_nullable_to_non_nullable
                      as int?,
            channel: freezed == channel
                ? _value.channel
                : channel // ignore: cast_nullable_to_non_nullable
                      as int?,
            linkSpeed: freezed == linkSpeed
                ? _value.linkSpeed
                : linkSpeed // ignore: cast_nullable_to_non_nullable
                      as double?,
            security: freezed == security
                ? _value.security
                : security // ignore: cast_nullable_to_non_nullable
                      as String?,
            networkId: freezed == networkId
                ? _value.networkId
                : networkId // ignore: cast_nullable_to_non_nullable
                      as int?,
            txLinkSpeed: freezed == txLinkSpeed
                ? _value.txLinkSpeed
                : txLinkSpeed // ignore: cast_nullable_to_non_nullable
                      as double?,
            rxLinkSpeed: freezed == rxLinkSpeed
                ? _value.rxLinkSpeed
                : rxLinkSpeed // ignore: cast_nullable_to_non_nullable
                      as double?,
            maxTxLinkSpeed: freezed == maxTxLinkSpeed
                ? _value.maxTxLinkSpeed
                : maxTxLinkSpeed // ignore: cast_nullable_to_non_nullable
                      as double?,
            maxRxLinkSpeed: freezed == maxRxLinkSpeed
                ? _value.maxRxLinkSpeed
                : maxRxLinkSpeed // ignore: cast_nullable_to_non_nullable
                      as double?,
            wifiStandard: freezed == wifiStandard
                ? _value.wifiStandard
                : wifiStandard // ignore: cast_nullable_to_non_nullable
                      as String?,
            ipAddress: freezed == ipAddress
                ? _value.ipAddress
                : ipAddress // ignore: cast_nullable_to_non_nullable
                      as String?,
            hasInternet: null == hasInternet
                ? _value.hasInternet
                : hasInternet // ignore: cast_nullable_to_non_nullable
                      as bool,
            inUse: null == inUse
                ? _value.inUse
                : inUse // ignore: cast_nullable_to_non_nullable
                      as bool,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$WifiInfoImplCopyWith<$Res>
    implements $WifiInfoCopyWith<$Res> {
  factory _$$WifiInfoImplCopyWith(
    _$WifiInfoImpl value,
    $Res Function(_$WifiInfoImpl) then,
  ) = __$$WifiInfoImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String ssid,
    String bssid,
    int rssi,
    bool rssiEstimated,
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
    bool hasInternet,
    bool inUse,
  });
}

/// @nodoc
class __$$WifiInfoImplCopyWithImpl<$Res>
    extends _$WifiInfoCopyWithImpl<$Res, _$WifiInfoImpl>
    implements _$$WifiInfoImplCopyWith<$Res> {
  __$$WifiInfoImplCopyWithImpl(
    _$WifiInfoImpl _value,
    $Res Function(_$WifiInfoImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of WifiInfo
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? ssid = null,
    Object? bssid = null,
    Object? rssi = null,
    Object? rssiEstimated = null,
    Object? frequency = freezed,
    Object? channel = freezed,
    Object? linkSpeed = freezed,
    Object? security = freezed,
    Object? networkId = freezed,
    Object? txLinkSpeed = freezed,
    Object? rxLinkSpeed = freezed,
    Object? maxTxLinkSpeed = freezed,
    Object? maxRxLinkSpeed = freezed,
    Object? wifiStandard = freezed,
    Object? ipAddress = freezed,
    Object? hasInternet = null,
    Object? inUse = null,
  }) {
    return _then(
      _$WifiInfoImpl(
        ssid: null == ssid
            ? _value.ssid
            : ssid // ignore: cast_nullable_to_non_nullable
                  as String,
        bssid: null == bssid
            ? _value.bssid
            : bssid // ignore: cast_nullable_to_non_nullable
                  as String,
        rssi: null == rssi
            ? _value.rssi
            : rssi // ignore: cast_nullable_to_non_nullable
                  as int,
        rssiEstimated: null == rssiEstimated
            ? _value.rssiEstimated
            : rssiEstimated // ignore: cast_nullable_to_non_nullable
                  as bool,
        frequency: freezed == frequency
            ? _value.frequency
            : frequency // ignore: cast_nullable_to_non_nullable
                  as int?,
        channel: freezed == channel
            ? _value.channel
            : channel // ignore: cast_nullable_to_non_nullable
                  as int?,
        linkSpeed: freezed == linkSpeed
            ? _value.linkSpeed
            : linkSpeed // ignore: cast_nullable_to_non_nullable
                  as double?,
        security: freezed == security
            ? _value.security
            : security // ignore: cast_nullable_to_non_nullable
                  as String?,
        networkId: freezed == networkId
            ? _value.networkId
            : networkId // ignore: cast_nullable_to_non_nullable
                  as int?,
        txLinkSpeed: freezed == txLinkSpeed
            ? _value.txLinkSpeed
            : txLinkSpeed // ignore: cast_nullable_to_non_nullable
                  as double?,
        rxLinkSpeed: freezed == rxLinkSpeed
            ? _value.rxLinkSpeed
            : rxLinkSpeed // ignore: cast_nullable_to_non_nullable
                  as double?,
        maxTxLinkSpeed: freezed == maxTxLinkSpeed
            ? _value.maxTxLinkSpeed
            : maxTxLinkSpeed // ignore: cast_nullable_to_non_nullable
                  as double?,
        maxRxLinkSpeed: freezed == maxRxLinkSpeed
            ? _value.maxRxLinkSpeed
            : maxRxLinkSpeed // ignore: cast_nullable_to_non_nullable
                  as double?,
        wifiStandard: freezed == wifiStandard
            ? _value.wifiStandard
            : wifiStandard // ignore: cast_nullable_to_non_nullable
                  as String?,
        ipAddress: freezed == ipAddress
            ? _value.ipAddress
            : ipAddress // ignore: cast_nullable_to_non_nullable
                  as String?,
        hasInternet: null == hasInternet
            ? _value.hasInternet
            : hasInternet // ignore: cast_nullable_to_non_nullable
                  as bool,
        inUse: null == inUse
            ? _value.inUse
            : inUse // ignore: cast_nullable_to_non_nullable
                  as bool,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$WifiInfoImpl implements _WifiInfo {
  const _$WifiInfoImpl({
    required this.ssid,
    required this.bssid,
    required this.rssi,
    this.rssiEstimated = false,
    this.frequency,
    this.channel,
    this.linkSpeed,
    this.security,
    this.networkId,
    this.txLinkSpeed,
    this.rxLinkSpeed,
    this.maxTxLinkSpeed,
    this.maxRxLinkSpeed,
    this.wifiStandard,
    this.ipAddress,
    this.hasInternet = true,
    this.inUse = true,
  });

  factory _$WifiInfoImpl.fromJson(Map<String, dynamic> json) =>
      _$$WifiInfoImplFromJson(json);

  @override
  final String ssid;
  @override
  final String bssid;
  @override
  final int rssi;
  @override
  @JsonKey()
  final bool rssiEstimated;
  @override
  final int? frequency;
  @override
  final int? channel;
  @override
  final double? linkSpeed;
  @override
  final String? security;
  @override
  final int? networkId;
  @override
  final double? txLinkSpeed;
  @override
  final double? rxLinkSpeed;
  @override
  final double? maxTxLinkSpeed;
  @override
  final double? maxRxLinkSpeed;
  @override
  final String? wifiStandard;
  @override
  final String? ipAddress;

  /// False when the WiFi is connected but Android found no internet on it.
  @override
  @JsonKey()
  final bool hasInternet;

  /// False when the phone is connected to the WiFi but sends its traffic over
  /// mobile data.
  @override
  @JsonKey()
  final bool inUse;

  @override
  String toString() {
    return 'WifiInfo(ssid: $ssid, bssid: $bssid, rssi: $rssi, rssiEstimated: $rssiEstimated, frequency: $frequency, channel: $channel, linkSpeed: $linkSpeed, security: $security, networkId: $networkId, txLinkSpeed: $txLinkSpeed, rxLinkSpeed: $rxLinkSpeed, maxTxLinkSpeed: $maxTxLinkSpeed, maxRxLinkSpeed: $maxRxLinkSpeed, wifiStandard: $wifiStandard, ipAddress: $ipAddress, hasInternet: $hasInternet, inUse: $inUse)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$WifiInfoImpl &&
            (identical(other.ssid, ssid) || other.ssid == ssid) &&
            (identical(other.bssid, bssid) || other.bssid == bssid) &&
            (identical(other.rssi, rssi) || other.rssi == rssi) &&
            (identical(other.rssiEstimated, rssiEstimated) ||
                other.rssiEstimated == rssiEstimated) &&
            (identical(other.frequency, frequency) ||
                other.frequency == frequency) &&
            (identical(other.channel, channel) || other.channel == channel) &&
            (identical(other.linkSpeed, linkSpeed) ||
                other.linkSpeed == linkSpeed) &&
            (identical(other.security, security) ||
                other.security == security) &&
            (identical(other.networkId, networkId) ||
                other.networkId == networkId) &&
            (identical(other.txLinkSpeed, txLinkSpeed) ||
                other.txLinkSpeed == txLinkSpeed) &&
            (identical(other.rxLinkSpeed, rxLinkSpeed) ||
                other.rxLinkSpeed == rxLinkSpeed) &&
            (identical(other.maxTxLinkSpeed, maxTxLinkSpeed) ||
                other.maxTxLinkSpeed == maxTxLinkSpeed) &&
            (identical(other.maxRxLinkSpeed, maxRxLinkSpeed) ||
                other.maxRxLinkSpeed == maxRxLinkSpeed) &&
            (identical(other.wifiStandard, wifiStandard) ||
                other.wifiStandard == wifiStandard) &&
            (identical(other.ipAddress, ipAddress) ||
                other.ipAddress == ipAddress) &&
            (identical(other.hasInternet, hasInternet) ||
                other.hasInternet == hasInternet) &&
            (identical(other.inUse, inUse) || other.inUse == inUse));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    ssid,
    bssid,
    rssi,
    rssiEstimated,
    frequency,
    channel,
    linkSpeed,
    security,
    networkId,
    txLinkSpeed,
    rxLinkSpeed,
    maxTxLinkSpeed,
    maxRxLinkSpeed,
    wifiStandard,
    ipAddress,
    hasInternet,
    inUse,
  );

  /// Create a copy of WifiInfo
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$WifiInfoImplCopyWith<_$WifiInfoImpl> get copyWith =>
      __$$WifiInfoImplCopyWithImpl<_$WifiInfoImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$WifiInfoImplToJson(this);
  }
}

abstract class _WifiInfo implements WifiInfo {
  const factory _WifiInfo({
    required final String ssid,
    required final String bssid,
    required final int rssi,
    final bool rssiEstimated,
    final int? frequency,
    final int? channel,
    final double? linkSpeed,
    final String? security,
    final int? networkId,
    final double? txLinkSpeed,
    final double? rxLinkSpeed,
    final double? maxTxLinkSpeed,
    final double? maxRxLinkSpeed,
    final String? wifiStandard,
    final String? ipAddress,
    final bool hasInternet,
    final bool inUse,
  }) = _$WifiInfoImpl;

  factory _WifiInfo.fromJson(Map<String, dynamic> json) =
      _$WifiInfoImpl.fromJson;

  @override
  String get ssid;
  @override
  String get bssid;
  @override
  int get rssi;
  @override
  bool get rssiEstimated;
  @override
  int? get frequency;
  @override
  int? get channel;
  @override
  double? get linkSpeed;
  @override
  String? get security;
  @override
  int? get networkId;
  @override
  double? get txLinkSpeed;
  @override
  double? get rxLinkSpeed;
  @override
  double? get maxTxLinkSpeed;
  @override
  double? get maxRxLinkSpeed;
  @override
  String? get wifiStandard;
  @override
  String? get ipAddress;

  /// False when the WiFi is connected but Android found no internet on it.
  @override
  bool get hasInternet;

  /// False when the phone is connected to the WiFi but sends its traffic over
  /// mobile data.
  @override
  bool get inUse;

  /// Create a copy of WifiInfo
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$WifiInfoImplCopyWith<_$WifiInfoImpl> get copyWith =>
      throw _privateConstructorUsedError;
}
