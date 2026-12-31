import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../models/hazard_marker.dart';
import '../services/cached_tile_provider.dart';
import '../theme/app_theme.dart';
import 'glass_container.dart';

/// Gaya peta dasar yang tersedia di seluruh layar peta DriveSafe.
enum MapLayerStyle {
  streets('Jalan'),
  satellite('Satelit'),
  hybrid('Hybrid');

  final String label;
  const MapLayerStyle(this.label);
}

const LatLng kDefaultMapCenter = LatLng(-7.0893, 110.0996);
const double kDefaultMapZoom = 15.5;

const String _esriBase =
    'https://server.arcgisonline.com/ArcGIS/rest/services/';
const String _userAgentPackage = 'com.example.drivesafe';

/// Menghasilkan lapisan tile sesuai gaya peta. Jalan memakai Esri Street Map
/// dengan cadangan OpenStreetMap; satelit dan hybrid memakai Esri Imagery.
List<Widget> buildBaseMapLayers(MapLayerStyle style) {
  TileLayer esri(String service, {String? fallbackUrl, int maxNativeZoom = 18}) {
    return TileLayer(
      urlTemplate: '$_esriBase$service/MapServer/tile/{z}/{y}/{x}',
      fallbackUrl: fallbackUrl,
      userAgentPackageName: _userAgentPackage,
      maxZoom: 20,
      maxNativeZoom: maxNativeZoom,
      tileProvider: CachedTileProvider(),
      errorTileCallback: (_, _, _) {},
    );
  }

  switch (style) {
    case MapLayerStyle.streets:
      return [
        esri(
          'World_Street_Map',
          fallbackUrl: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        ),
      ];
    case MapLayerStyle.satellite:
      return [
        esri(
          'World_Imagery',
          fallbackUrl: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        ),
      ];
    case MapLayerStyle.hybrid:
      return [
        esri(
          'World_Imagery',
          fallbackUrl: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        ),
        esri('Reference/World_Boundaries_and_Places'),
      ];
  }
}

/// Segmented control gaya pil kaca untuk memilih jenis peta.
class MapStyleSwitcher extends StatelessWidget {
  final MapLayerStyle value;
  final ValueChanged<MapLayerStyle> onChanged;

  const MapStyleSwitcher({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final styles = MapLayerStyle.values;
    const itemWidth = 74.0;
    final totalWidth = itemWidth * styles.length + 6;
    final index = styles.indexOf(value);

    return GlassContainer(
      padding: const EdgeInsets.all(3),
      borderRadius: 99,
      blur: 20,
      child: SizedBox(
        width: totalWidth,
        height: 32,
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutBack,
              left: index * itemWidth,
              top: 0,
              bottom: 0,
              width: itemWidth,
              child: Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.17)
                      : Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                for (final style in styles)
                  SizedBox(
                    width: itemWidth,
                    height: 32,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => onChanged(style),
                        child: Center(
                          child: Text(
                            style.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: style == value
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: style == value
                                  ? AppTheme.inkOf(context)
                                  : AppTheme.muteOf(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Tombol bulat kaca untuk kontrol peta (lokasi, fokus rute, dll.).
class MapRoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;
  final double size;

  const MapRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.size = 46,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GlassContainer(
        width: size,
        height: size,
        padding: EdgeInsets.zero,
        borderRadius: size / 2,
        blur: 18,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: Icon(
              icon,
              size: size * 0.46,
              color: active ? AppTheme.iosBlue : AppTheme.inkOf(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Label atribusi kecil untuk tile peta.
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppTheme.glassOf(context, opacity: 0.62),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: AppTheme.lineOf(context).withValues(alpha: 0.5),
            width: 0.8,
          ),
        ),
        child: Text(
          'Peta © Esri · OpenStreetMap',
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: AppTheme.muteOf(context),
          ),
        ),
      ),
    );
  }
}

/// Pin penanda bahaya di peta.
class HazardMapPin extends StatelessWidget {
  final HazardType type;
  final bool active;
  final bool selected;

  const HazardMapPin({
    super.key,
    required this.type,
    this.active = true,
    this.selected = false,
  });

  static IconData iconFor(HazardType type) {
    switch (type) {
      case HazardType.polisiTidur:
        return Icons.speed_rounded;
      case HazardType.lubang:
        return Icons.warning_amber_rounded;
      case HazardType.tikungan:
        return Icons.turn_right_rounded;
      case HazardType.rawan:
        return Icons.report_problem_rounded;
      case HazardType.lainnya:
        return Icons.priority_high_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = selected ? 42.0 : 36.0;
    final color = active ? AppTheme.iosOrange : AppTheme.iosGrey;
    return AnimatedScale(
      scale: selected ? 1.08 : 1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white,
            width: selected ? 3.2 : 2.4,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.38),
              blurRadius: selected ? 16 : 10,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          iconFor(type),
          size: selected ? 21 : 17,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Penanda posisi kendaraan saat ini dengan arah hadap.
class CurrentLocationMarker extends StatelessWidget {
  final double headingDegrees;

  const CurrentLocationMarker({super.key, this.headingDegrees = 0});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: AppTheme.iosBlue.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
        border: Border.all(
          color: AppTheme.iosBlue.withValues(alpha: 0.35),
          width: 2,
        ),
      ),
      child: Transform.rotate(
        angle: headingDegrees * math.pi / 180,
        child: const Icon(
          Icons.navigation_rounded,
          color: AppTheme.iosBlue,
          size: 24,
        ),
      ),
    );
  }
}

/// Penanda titik awal/akhir rute pada peta detail perjalanan.
class RouteEndpointMarker extends StatelessWidget {
  final Color color;
  final bool isEnd;

  const RouteEndpointMarker({
    super.key,
    required this.color,
    this.isEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isEnd) {
      return Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: const Icon(Icons.flag_rounded, color: Colors.white, size: 17),
      );
    }
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 7,
            offset: const Offset(0, 2),
          ),
        ],
      ),
    );
  }
}

/// Menghitung padding kamera agar peta tidak tertutup header/HUD bawah.
EdgeInsets mapFitPadding(BuildContext context, {double bottom = 280}) {
  final top = MediaQuery.paddingOf(context).top + 130;
  final bottomInset = MediaQuery.paddingOf(context).bottom + bottom;
  return EdgeInsets.fromLTRB(44, top, 44, bottomInset);
}
