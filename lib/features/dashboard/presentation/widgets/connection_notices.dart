import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../../data/models/wifi_info.dart';
import '../../../../data/services/wifi_info_service.dart';

/// What the user can do so that Android tells the network name.
enum LocationProblem { notAllowed, blocked, switchedOff }

/// Why the network name is hidden. Null when nothing is in the way.
final locationProblemProvider =
    FutureProvider.autoDispose<LocationProblem?>((ref) async {
  const permission = Permission.locationWhenInUse;
  final status = await permission.status;
  if (status.isPermanentlyDenied) return LocationProblem.blocked;
  if (!status.isGranted) return LocationProblem.notAllowed;
  final service = await permission.serviceStatus;
  return service.isEnabled ? null : LocationProblem.switchedOff;
});

/// Explains values that are missing although the phone is connected: a WiFi
/// without internet, or a network name that Android hides.
class ConnectionNotices extends ConsumerWidget {
  final WifiInfo wifi;
  const ConnectionNotices({super.key, required this.wifi});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nameHidden = wifi.ssid == WifiInfoService.unknownSsid;
    final problem =
        nameHidden ? ref.watch(locationProblemProvider).valueOrNull : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wifi.hasInternet)
          _Notice(
            icon: Icons.cloud_off_rounded,
            title: 'This WiFi has no internet',
            text: wifi.inUse
                ? 'The phone is connected to the router, but the router does '
                    'not reach the internet.'
                : 'The phone is connected to the router, but uses mobile data '
                    'for the internet. Latency and packet loss are not '
                    'measured.',
          ),
        if (problem != null)
          _Notice(
            icon: Icons.location_off_rounded,
            title: 'The network name is hidden',
            text: switch (problem) {
              LocationProblem.switchedOff =>
                'Turn on location on the phone to see the name, the security '
                    'and the networks nearby. Android shows them only with '
                    'location on.',
              _ =>
                'Allow location to see the name, the security and the '
                    'networks nearby. Android asks for it. The app does not '
                    'use or store where you are.',
            },
            action: switch (problem) {
              LocationProblem.notAllowed => 'Allow',
              LocationProblem.blocked => 'Open settings',
              LocationProblem.switchedOff => null,
            },
            onAction: () async {
              if (problem == LocationProblem.blocked) {
                await openAppSettings();
              } else {
                final status = await Permission.locationWhenInUse.request();
                // Android shows no question once it was refused for good.
                if (status.isPermanentlyDenied) await openAppSettings();
              }
              ref.invalidate(locationProblemProvider);
            },
          ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  const _Notice({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: const Color(0xFFB35F00)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1A2E),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: const Color(0xFF1A1A2E).withValues(alpha: 0.7),
                  ),
                ),
                if (action != null)
                  TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      alignment: Alignment.centerLeft,
                    ),
                    child: Text(action!),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
