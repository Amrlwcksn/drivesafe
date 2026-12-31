import 'package:material_ui/material_ui.dart';

/// Utilitas breakpoint responsif untuk ponsel Android/iPhone dan tablet.
class Responsive {
  Responsive._();

  static const double compactPhoneMaxWidth = 380;
  static const double tabletMinWidth = 600;
  static const double railMinWidth = 720;

  static double widthOf(BuildContext context) =>
      MediaQuery.sizeOf(context).width;

  static bool isCompactPhone(BuildContext context) =>
      widthOf(context) < compactPhoneMaxWidth;

  static bool isTablet(BuildContext context) =>
      widthOf(context) >= tabletMinWidth;

  static bool useSideRail(BuildContext context) =>
      widthOf(context) >= railMinWidth;

  /// Jarak bawah yang harus disisakan agar konten tidak tertutup navigasi
  /// mengambang pada ponsel (0 saat memakai side rail di tablet).
  static double bottomNavClearance(
    BuildContext context, {
    double phoneNavHeight = 92,
  }) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    if (useSideRail(context)) return bottomInset;
    return bottomInset + phoneNavHeight;
  }
}

/// Membatasi lebar maksimum konten di layar tablet agar tetap nyaman dibaca.
class ResponsiveCenter extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsiveCenter({
    super.key,
    required this.child,
    this.maxWidth = 840,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
