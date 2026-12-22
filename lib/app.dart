import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'core/theme/app_theme.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/about/presentation/about_screen.dart';
import 'features/diagnostics/presentation/diagnostics_screen.dart';
import 'features/heatmap/presentation/maps_tab.dart';

class WifiMeasureApp extends StatelessWidget {
  const WifiMeasureApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WiFi Vitals',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: const MainScreen(),
    );
  }
}

/// The three sections of the app. It opens with the one in the middle.
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  static const _sections = [
    ('Maps', Icons.map_outlined, MapsTab()),
    ('Dashboard', Icons.speed_rounded, DashboardScreen()),
    ('Diagnostics', Icons.monitor_heart_outlined, DiagnosticsScreen()),
  ];
  static const _dashboard = 1;

  final _pages = PageController(initialPage: _dashboard);
  int _section = _dashboard;

  /// The section that was tapped, while the pages before it pass by.
  int? _goingTo;

  @override
  void initState() {
    super.initState();
    // Request location permission once after the first frame. Fire-and-forget —
    // do NOT await, as the iOS permission dialog blocks the main thread
    // run loop which would freeze Dart timers in the polling loop.
    // Must be post-frame to ensure plugins are fully registered.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Permission.locationWhenInUse.request();
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _goTo(int section) async {
    _goingTo = section;
    setState(() => _section = section);
    await _pages.animateToPage(
      section,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
    if (_goingTo == section) _goingTo = null;
  }

  void _onPageChanged(int section) {
    if (_goingTo == null) setState(() => _section = section);
  }

  void _openAbout() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      bottomNavigationBar: _BottomBar(
        sections: [for (final (name, icon, _) in _sections) (name, icon)],
        selected: _section,
        onTap: _goTo,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _AppHeader(onAbout: _openAbout),
            // A swipe changes the section too.
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: _onPageChanged,
                children: [for (final (_, _, page) in _sections) page],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppHeader extends StatelessWidget {
  final VoidCallback onAbout;
  const _AppHeader({required this.onAbout});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE3E5EC))),
      ),
      padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [Color(0xFF0099FF), Color(0xFF7C4DFF)],
                ).createShader(bounds),
                child: const Text(
                  'WiFi Vitals',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onAbout,
            tooltip: 'About the app',
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: const Icon(Icons.info_outline_rounded,
                color: Color(0xFF5B6172)),
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final List<(String, IconData)> sections;
  final int selected;
  final ValueChanged<int> onTap;

  const _BottomBar({
    required this.sections,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE3E5EC))),
      ),
      child: SafeArea(
        top: false,
        // Three names next to each other leave no space for more.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                for (final (i, (name, icon)) in sections.indexed)
                  Expanded(child: _buildSection(i, name, icon)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSection(int index, String name, IconData icon) {
    final isSelected = index == selected;
    final color =
        isSelected ? const Color(0xFF007ACC) : const Color(0xFF5B6172);
    return Semantics(
      selected: isSelected,
      button: true,
      child: InkWell(
        onTap: () => onTap(index),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 24, color: color),
              const SizedBox(height: 3),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
