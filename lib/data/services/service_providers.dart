import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'ping_service.dart';
import 'wifi_info_service.dart';

final wifiInfoServiceProvider = Provider((ref) => WifiInfoService());
final pingServiceProvider = Provider((ref) => PingService());
