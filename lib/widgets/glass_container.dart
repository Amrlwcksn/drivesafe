import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Liquid-glass panel used across DriveSafe.
///
/// It combines a translucent fill, real backdrop blur and a bright inner edge,
/// matching the floating glass language of the route viewer reference.
class GlassContainer extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? borderRadius;
  final double? blur;
  final double? opacity;
  final Color? color;
  final Color? borderColor;
  final BoxBorder? border;

  const GlassContainer({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.borderRadius,
    this.blur,
    this.opacity,
    this.color,
    this.borderColor,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius ?? 22.0;
    final effectiveColor = color != null
        ? (opacity != null ? color!.withValues(alpha: opacity!) : color!)
        : AppTheme.glassOf(
            context,
            opacity: opacity ?? (isDark ? 0.72 : 0.74),
          );
    final edgeColor =
        borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.80));
    final rawSigma = blur ?? 12.0;
    final sigma = rawSigma <= 0 ? 0.0 : rawSigma.clamp(1.0, 14.0).toDouble();

    final innerContent = Container(
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: border ?? Border.all(color: edgeColor, width: 1.2),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            effectiveColor,
            isDark
                ? const Color(0xFF141418).withValues(alpha: 0.78)
                : Colors.white.withValues(alpha: 0.76),
          ],
        ),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );

    return RepaintBoundary(
      child: Container(
        width: width,
        height: height,
        margin: margin,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.09),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: sigma > 0
            ? ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                  child: innerContent,
                ),
              )
            : innerContent,
      ),
    );
  }
}
