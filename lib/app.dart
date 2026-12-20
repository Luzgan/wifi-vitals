import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'core/theme/app_theme.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/about/presentation/about_screen.dart';
import 'features/diagnostics/presentation/diagnostics_screen.dart';
import 'features/heatmap/presentation/heatmap_tab.dart';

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

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen>
    with SingleTickerProviderStateMixin {
  final PageController _pageController = PageController();
  late final TabController _tabController;

  static const _tabs = ['Dashboard', 'Diagnostics', 'Heatmap', 'About'];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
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
    _tabController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _onTabTapped(int index) {
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _onPageChanged(int index) {
    _tabController.index = index;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      body: SafeArea(
        child: Column(
          children: [
            // App title + tab bar
            Container(
              color: Colors.white,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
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
                  // Tab bar
                  TabBar(
                    controller: _tabController,
                    onTap: _onTabTapped,
                    isScrollable: true,
                    tabAlignment: TabAlignment.center,
                    labelColor: const Color(0xFF0099FF),
                    unselectedLabelColor: const Color(0x4D1A1A2E),
                    labelStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    indicatorColor: const Color(0xFF0099FF),
                    indicatorWeight: 2,
                    indicatorSize: TabBarIndicatorSize.label,
                    dividerColor: const Color(0x0F000000),
                    dividerHeight: 2,
                    overlayColor:
                        WidgetStateProperty.all(Colors.transparent),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    labelPadding:
                        const EdgeInsets.symmetric(horizontal: 14),
                    tabs: _tabs.map((t) => Tab(text: t)).toList(),
                  ),
                ],
              ),
            ),
            // Swipeable pages
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: _onPageChanged,
                children: const [
                  DashboardScreen(),
                  DiagnosticsScreen(),
                  HeatmapTab(),
                  AboutScreen(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
