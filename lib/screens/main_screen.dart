import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/responsive.dart';
import '../providers/trip_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/app_background.dart';
import '../widgets/glass_container.dart';
import 'drive_screen.dart';
import 'markers_screen.dart';
import 'settings_screen.dart';
import 'trips_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  /// Jarak dari tepi bawah layar yang perlu disisakan konten halaman agar
  /// tidak tertutup navigasi kaca mengambang (di luar safe-area bawah).
  static const double navClearance = 92;

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<TripProvider>().initialize();
    });
  }

  Widget _buildPage() {
    switch (_index) {
      case 0:
        return const DriveScreen();
      case 1:
        return const TripsScreen();
      case 2:
        return const MarkersScreen();
      default:
        return const SettingsScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final useRail = Responsive.useSideRail(context);
    final navItems = [
      (
        icon: Icons.two_wheeler_outlined,
        selectedIcon: Icons.two_wheeler_rounded,
        label: 'Berkendara',
      ),
      (
        icon: Icons.route_outlined,
        selectedIcon: Icons.route_rounded,
        label: 'Perjalanan',
      ),
      (
        icon: Icons.warning_amber_outlined,
        selectedIcon: Icons.warning_amber_rounded,
        label: 'Penanda',
      ),
      (
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings_rounded,
        label: 'Pengaturan',
      ),
    ];

    if (useRail) {
      return AppBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Row(
            children: [
              SafeArea(
                right: false,
                minimum: const EdgeInsets.fromLTRB(12, 12, 0, 12),
                child: GlassContainer(
                  width: 92,
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 6,
                  ),
                  borderRadius: 28,
                  opacity: 0.84,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < navItems.length; i++) ...[
                        _RailNavItem(
                          icon: navItems[i].icon,
                          selectedIcon: navItems[i].selectedIcon,
                          label: navItems[i].label,
                          selected: _index == i,
                          onTap: () => setState(() => _index = i),
                        ),
                        if (i < navItems.length - 1) const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(child: _buildPage()),
            ],
          ),
        ),
      );
    }

    return AppBackground(
      child: Scaffold(
        extendBody: true,
        backgroundColor: Colors.transparent,
        body: _buildPage(),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: GlassContainer(
                padding: const EdgeInsets.all(6),
                borderRadius: 28,
                opacity: 0.82,
                child: SizedBox(
                  height: 58,
                  child: Row(
                    children: [
                      for (var i = 0; i < navItems.length; i++)
                        _NavItem(
                          icon: navItems[i].icon,
                          selectedIcon: navItems[i].selectedIcon,
                          label: navItems[i].label,
                          selected: _index == i,
                          onTap: () => setState(() => _index = i),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = selected ? AppTheme.iosBlue : AppTheme.muteOf(context);
    final activeColor = isDark
        ? AppTheme.iosBlue.withValues(alpha: 0.2)
        : AppTheme.iosBlue.withValues(alpha: 0.1);

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: selected ? activeColor : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(selected ? selectedIcon : icon, size: 22, color: color),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1,
                    color: color,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailNavItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _RailNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = selected ? AppTheme.iosBlue : AppTheme.muteOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: selected
              ? AppTheme.iosBlue.withValues(alpha: isDark ? 0.22 : 0.12)
              : Colors.transparent,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? selectedIcon : icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
