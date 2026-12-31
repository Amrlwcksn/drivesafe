import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../core/utils/responsive.dart';
import '../models/trip_session.dart';
import '../providers/trip_provider.dart';
import '../services/database_service.dart';
import '../services/trip_export_service.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_container.dart';
import 'main_screen.dart';
import 'trip_detail_screen.dart';

class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key});

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  List<TripSession>? _trips;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final trips = await DatabaseService.instance.getTripSessions();
      if (!mounted) return;
      setState(() {
        _trips = trips;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _trips = [];
        _error = e.toString();
      });
    }
  }

  Future<void> _openDetail(int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TripDetailScreen(tripSessionId: id),
      ),
    );
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    context.read<TripProvider>().refreshTotalDistance();
  }

  Future<void> _exportAllJson() async {
    if (_exporting || _trips == null || _trips!.isEmpty) return;
    setState(() => _exporting = true);
    try {
      final savedPath = await TripExportService().exportAllTripsToFile();
      if (!mounted) return;
      if (savedPath != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Disimpan di $savedPath')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal menyimpan ke folder Download/drivesave/.'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengunduh JSON: $e')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final navClearance = Responsive.bottomNavClearance(
      context,
      phoneNavHeight: MainScreen.navClearance + 16,
    ) + (Responsive.useSideRail(context) ? 16 : 0);
    final isTablet = Responsive.isTablet(context);
    return SafeArea(
      bottom: false,
      child: ResponsiveCenter(
        maxWidth: 1040,
        child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppTheme.iosBlue.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.route_rounded,
                        size: 20,
                        color: AppTheme.iosBlue,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Perjalanan',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                          ),
                          Text(
                            _trips == null
                                ? 'Memuat arsip offline...'
                                : '${_trips!.length} perjalanan tersimpan offline',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.muteOf(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_trips != null && _trips!.isNotEmpty) ...[
                      IconButton(
                        tooltip: 'Unduh semua perjalanan (.json)',
                        onPressed: _exporting ? null : _exportAllJson,
                        style: IconButton.styleFrom(
                          backgroundColor: AppTheme.glassOf(
                            context,
                            opacity: 0.72,
                          ),
                        ),
                        icon: _exporting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_rounded),
                      ),
                      const SizedBox(width: 6),
                    ],
                    IconButton(
                      tooltip: 'Muat ulang',
                      onPressed: _load,
                      style: IconButton.styleFrom(
                        backgroundColor: AppTheme.glassOf(
                          context,
                          opacity: 0.72,
                        ),
                      ),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: GlassContainer(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Gagal memuat arsip: $_error',
                      style: const TextStyle(
                        color: AppTheme.iosRed,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            if (_trips == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_trips!.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyTrips(),
              )
            else if (isTablet)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, navClearance),
                sliver: SliverGrid.builder(
                  gridDelegate:
                      const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 500,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        mainAxisExtent: 158,
                      ),
                  itemCount: _trips!.length,
                  itemBuilder: (context, index) {
                    final trip = _trips![index];
                    return _TripCard(
                      trip: trip,
                      index: index,
                      onTap: () => _openDetail(trip.id!),
                    );
                  },
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, navClearance),
                sliver: SliverList.separated(
                  itemCount: _trips!.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final trip = _trips![index];
                    return _TripCard(
                      trip: trip,
                      index: index,
                      onTap: () => _openDetail(trip.id!),
                    );
                  },
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }
}

class _EmptyTrips extends StatelessWidget {
  const _EmptyTrips();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 100),
        child: GlassContainer(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppTheme.iosBlue.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.route_rounded,
                  size: 32,
                  color: AppTheme.iosBlue,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Belum ada arsip perjalanan',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Mulai perjalanan dari tab Berkendara untuk merekam rute GPS. '
                'Perjalanan selesai otomatis tersimpan offline.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppTheme.muteOf(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  final TripSession trip;
  final int index;
  final VoidCallback onTap;

  const _TripCard({
    required this.trip,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      padding: EdgeInsets.zero,
      borderRadius: 24,
      blur: 0,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppTheme.iosBlue.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        Icons.trip_origin_rounded,
                        size: 17,
                        color: AppTheme.iosBlue,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatDateTime(trip.startedAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              letterSpacing: -0.2,
                            ),
                          ),
                          Text(
                            'Perjalanan #${index + 1}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.muteOf(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (trip.editedManually)
                      Container(
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.iosOrange.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Text(
                          'Diedit',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.iosOrange,
                          ),
                        ),
                      ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppTheme.muteOf(context),
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.softOf(context).withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _MiniStat(
                          icon: Icons.straighten_rounded,
                          label: formatDistanceKm(trip.distanceKm),
                        ),
                      ),
                      Expanded(
                        child: _MiniStat(
                          icon: Icons.timer_outlined,
                          label: formatDuration(trip.durationSec),
                        ),
                      ),
                      Expanded(
                        child: _MiniStat(
                          icon: Icons.speed_rounded,
                          label: '${trip.avgSpeedKmh.toStringAsFixed(0)} km/j',
                        ),
                      ),
                    ],
                  ),
                ),
                if (trip.notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    trip.notes.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                      color: AppTheme.muteOf(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MiniStat({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: AppTheme.muteOf(context)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
