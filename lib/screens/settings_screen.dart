import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/responsive.dart';
import '../models/voice_pack.dart';
import '../providers/settings_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/voice_pack_provider.dart';
import '../services/voice_pack_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_container.dart';
import 'main_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _distanceKmController;
  late final TextEditingController _distanceMinController;
  late double _speedLimit;
  late double _hazardRadius;
  late double _voiceVolume;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    _distanceKmController = TextEditingController(
      text: settings.distanceAnnounceKm.toString(),
    );
    _distanceMinController = TextEditingController(
      text: settings.distanceAnnounceMin.toString(),
    );
    _speedLimit = settings.speedLimitKmh;
    _hazardRadius = settings.hazardRadiusDefaultM;
    _voiceVolume = settings.voiceVolume;
  }

  @override
  void dispose() {
    _distanceKmController.dispose();
    _distanceMinController.dispose();
    super.dispose();
  }

  Future<void> _saveDistanceAnnouncement() async {
    final settings = context.read<SettingsProvider>();
    final km = double.tryParse(
      _distanceKmController.text.trim().replaceAll(',', '.'),
    );
    final minutes = int.tryParse(_distanceMinController.text.trim());
    if (km == null || km < 0) {
      _distanceKmController.text = settings.distanceAnnounceKm.toString();
    } else {
      await settings.setDistanceAnnounceKm(km);
      _distanceKmController.text = settings.distanceAnnounceKm.toString();
    }
    if (minutes == null || minutes < 0) {
      _distanceMinController.text = settings.distanceAnnounceMin.toString();
    } else {
      await settings.setDistanceAnnounceMin(minutes);
      _distanceMinController.text = settings.distanceAnnounceMin.toString();
    }
  }

  Future<void> _importVoicePack() async {
    final packs = context.read<VoicePackProvider>();
    try {
      final imported = await packs.importPack();
      if (!mounted || imported == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Paket suara "${imported.name}" diimpor dan diaktifkan.',
          ),
        ),
      );
    } on VoicePackException catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Paket suara ditolak'),
          content: SingleChildScrollView(
            child: Text(e.message, style: const TextStyle(fontSize: 13)),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _exportTemplate() async {
    final packs = context.read<VoicePackProvider>();
    try {
      final saved = await packs.exportTemplatePack();
      if (!mounted) return;
      if (saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Template ${VoicePackRepository.templateFileName} disimpan.',
            ),
          ),
        );
      } else if (packs.error != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(packs.error!)));
      }
    } on VoicePackException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _showTemplateGuide() async {
    final packs = context.read<VoicePackProvider>();
    String manifestText;
    try {
      manifestText = await packs.loadTemplateManifest();
    } catch (_) {
      manifestText = '// Manifest contoh tidak dapat dimuat.';
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final content = _TemplateGuideContent(manifestText: manifestText);
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 36,
          ),
          child: GlassContainer(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            borderRadius: 26,
            opacity: 0.96,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppTheme.iosBlue.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.menu_book_rounded,
                        size: 19,
                        color: AppTheme.iosBlue,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Panduan Paket .dsvoice',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      tooltip: 'Tutup',
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(child: SingleChildScrollView(child: content)),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: manifestText));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Manifest template disalin.'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Salin manifest.json'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _deleteVoicePack(VoicePack pack) async {
    final packs = context.read<VoicePackProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus paket suara?'),
        content: Text('Paket "${pack.name}" akan dihapus dari perangkat.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await packs.deletePack(pack.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Paket suara dihapus.')));
    } on VoicePackException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final voicePacks = context.watch<VoicePackProvider>();
    final navClearance =
        Responsive.bottomNavClearance(
          context,
          phoneNavHeight: MainScreen.navClearance + 16,
        ) +
        (Responsive.useSideRail(context) ? 16 : 0);

    return SafeArea(
      bottom: false,
      child: ResponsiveCenter(
        maxWidth: 760,
        child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, navClearance),
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppTheme.iosBlue.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.settings_rounded,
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
                      'Pengaturan',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                    ),
                    Text(
                      'Peringatan GPS, paket suara, dan tampilan',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muteOf(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ---------------- Peringatan berkendara ----------------
          GlassContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SectionTitle(
                  icon: Icons.speed_rounded,
                  title: 'Peringatan Berkendara',
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text(
                      'Batas kecepatan',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    Text(
                      '${_speedLimit.round()} km/jam',
                      style: const TextStyle(
                        color: AppTheme.iosBlue,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _speedLimit.clamp(20, 200).toDouble(),
                  min: 20,
                  max: 200,
                  divisions: 36,
                  label: '${_speedLimit.round()} km/jam',
                  onChanged: (value) => setState(() => _speedLimit = value),
                  onChangeEnd: (value) =>
                      context.read<SettingsProvider>().setSpeedLimitKmh(value),
                ),
                Text(
                  'Peringatan overspeed berbunyi setelah melewati batas 4 detik, '
                  'dengan jeda 45 detik agar tidak berulang.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: AppTheme.muteOf(context),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _distanceKmController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _saveDistanceAnnouncement(),
                        decoration: const InputDecoration(
                          labelText: 'Info jarak tiap (km)',
                          helperText: '0 = nonaktif',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _distanceMinController,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _saveDistanceAnnouncement(),
                        decoration: const InputDecoration(
                          labelText: 'Info waktu tiap (menit)',
                          helperText: '0 = nonaktif',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _saveDistanceAnnouncement,
                    child: const Text('Simpan interval'),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text(
                      'Radius default penanda bahaya',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    Text(
                      '${_hazardRadius.round()} m',
                      style: const TextStyle(
                        color: AppTheme.iosBlue,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _hazardRadius.clamp(50, 1000).toDouble(),
                  min: 50,
                  max: 1000,
                  divisions: 95,
                  label: '${_hazardRadius.round()} m',
                  onChanged: (value) => setState(() => _hazardRadius = value),
                  onChangeEnd: (value) => context
                      .read<SettingsProvider>()
                      .setHazardRadiusDefaultM(value),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ---------------- Paket suara ----------------
          GlassContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SectionTitle(
                  icon: Icons.record_voice_over_rounded,
                  title: 'Paket Suara',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      _voiceVolume <= 0
                          ? Icons.volume_off_rounded
                          : _voiceVolume < 0.5
                          ? Icons.volume_down_rounded
                          : Icons.volume_up_rounded,
                      size: 18,
                      color: AppTheme.iosBlue,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Volume suara',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    Text(
                      _voiceVolume > 1.0
                          ? '${(_voiceVolume * 100).round()}% (Boost)'
                          : '${(_voiceVolume * 100).round()}%',
                      style: const TextStyle(
                        color: AppTheme.iosBlue,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _voiceVolume.clamp(0.0, 2.0).toDouble(),
                  min: 0.0,
                  max: 2.0,
                  divisions: 20,
                  label: '${(_voiceVolume * 100).round()}%',
                  onChanged: (value) {
                    setState(() => _voiceVolume = value);
                    context.read<SettingsProvider>().setVoiceVolume(value);
                  },
                ),
                Divider(color: AppTheme.lineOf(context)),
                const SizedBox(height: 6),
                if (voicePacks.loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (voicePacks.packs.isEmpty)
                  Text(
                    'Belum ada paket suara terpasang.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.muteOf(context),
                    ),
                  )
                else ...[
                  for (final pack in voicePacks.packs)
                    _VoicePackRow(
                      pack: pack,
                      selected: voicePacks.activePack?.id == pack.id,
                      onTap: () =>
                          context.read<VoicePackProvider>().selectPack(pack.id),
                      onDelete: pack.builtIn
                          ? null
                          : () => _deleteVoicePack(pack),
                    ),
                  if (voicePacks.error != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      voicePacks.error!,
                      style: const TextStyle(
                        color: AppTheme.iosOrange,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: voicePacks.importing ? null : _importVoicePack,
                  icon: voicePacks.importing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.file_upload_outlined),
                  label: Text(
                    voicePacks.importing
                        ? 'Mengimpor...'
                        : 'Impor Paket Suara (.dsvoice)',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Paket .dsvoice berisi manifest.json dan klip audio — tanpa '
                  'kode. Semua balasan suara diputar dari klip paket aktif; satu '
                  'karakter aktif pada satu waktu. Mengubah teks di manifest '
                  'tidak mengubah audio, jadi ganti klipnya untuk mengubah suara.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: AppTheme.muteOf(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ---------------- Panduan & template .dsvoice ----------------
          GlassContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SectionTitle(
                  icon: Icons.auto_stories_rounded,
                  title: 'Buat Paket Suara (.dsvoice)',
                ),
                const SizedBox(height: 8),
                Text(
                  'Paket suara adalah arsip ZIP bernama .dsvoice berisi '
                  'manifest.json di root dan folder audio. Tanpa kode apa pun.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: AppTheme.muteOf(context),
                  ),
                ),
                const SizedBox(height: 10),
                const _GuideStep(
                  number: '1',
                  text:
                      'Siapkan klip audio (mp3, ogg, opus, wav, m4a, atau aac) '
                      'untuk sapaan intercom, mulai/selesai perjalanan, semua '
                      'respons GPS wajib, dan angka/kata dasar.',
                ),
                const _GuideStep(
                  number: '2',
                  text:
                      'Buat manifest.json dengan schemaVersion 1, id unik, '
                      'name, accent, responses, numbers, dan words.',
                ),
                const _GuideStep(
                  number: '3',
                  text:
                      'Susun folder audio sesuai path di manifest. Semua path '
                      'relatif, tanpa ../, maksimal 8 MB per klip dan 50 MB total.',
                ),
                const _GuideStep(
                  number: '4',
                  text:
                      'Bungkus manifest.json + folder audio menjadi ZIP, ubah '
                      'ekstensi menjadi .dsvoice, lalu impor di bagian Paket Suara.',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _showTemplateGuide,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                        ),
                        icon: const Icon(Icons.menu_book_outlined, size: 17),
                        label: const Text(
                          'Panduan & Template',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: voicePacks.exporting
                            ? null
                            : _exportTemplate,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                        ),
                        icon: voicePacks.exporting
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.download_rounded, size: 17),
                        label: const Text(
                          'Ekspor Template',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Tombol Ekspor Template menghasilkan file .dsvoice siap impor '
                  'berisi manifest contoh dan klip audio bawaan. Ganti klip '
                  'audio dan sesuaikan manifest.json untuk membuat suara Anda '
                  'sendiri.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: AppTheme.muteOf(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ---------------- Tampilan & info ----------------
          GlassContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SectionTitle(
                  icon: Icons.palette_outlined,
                  title: 'Tampilan',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(
                    theme.isDarkMode
                        ? Icons.dark_mode_rounded
                        : Icons.light_mode_rounded,
                  ),
                  title: const Text('Mode gelap'),
                  value: theme.isDarkMode,
                  onChanged: (value) => theme.toggleTheme(value),
                ),
                Divider(color: AppTheme.lineOf(context)),
                const Row(
                  children: [
                    Icon(
                      Icons.cloud_off_rounded,
                      size: 18,
                      color: AppTheme.iosGreen,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'DriveSafe bekerja offline. Semua trip, titik rute, penanda, '
                        'dan pengaturan tersimpan lokal di perangkat ini tanpa '
                        'backend atau sinkronisasi cloud.',
                        style: TextStyle(fontSize: 12, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _VoicePackRow extends StatelessWidget {
  final VoicePack pack;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const _VoicePackRow({
    required this.pack,
    required this.selected,
    required this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(11, 9, 6, 9),
            decoration: BoxDecoration(
              color: selected
                  ? AppTheme.iosBlue.withValues(alpha: 0.1)
                  : AppTheme.softOf(context).withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? AppTheme.iosBlue.withValues(alpha: 0.35)
                    : AppTheme.lineOf(context).withValues(alpha: 0.45),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? AppTheme.iosBlue : AppTheme.muteOf(context),
                  size: 21,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pack.builtIn ? '${pack.name} • bawaan' : pack.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${pack.accent} • ${pack.id}'
                        '${pack.description.isEmpty ? '' : '\n${pack.description}'}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.3,
                          color: AppTheme.muteOf(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (onDelete != null)
                  IconButton(
                    tooltip: 'Hapus paket',
                    onPressed: onDelete,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  final String number;
  final String text;

  const _GuideStep({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 21,
            height: 21,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTheme.iosBlue.withValues(alpha: 0.13),
              shape: BoxShape.circle,
            ),
            child: Text(
              number,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppTheme.iosBlue,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;

  const _SectionTitle({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppTheme.iosBlue.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: AppTheme.iosBlue),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _TemplateGuideContent extends StatelessWidget {
  final String manifestText;

  const _TemplateGuideContent({required this.manifestText});

  @override
  Widget build(BuildContext context) {
    final codeBg = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF111114)
        : const Color(0xFFF2F2F4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Struktur file .dsvoice',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        _CodeBlock(
          background: codeBg,
          text:
              'nama-paket.dsvoice\n'
              '├── manifest.json\n'
              '└── audio/\n'
              '    ├── numbers/0.mp3 ...\n'
              '    ├── words/hundred.mp3 ...\n'
              '    └── responses/...',
        ),
        const SizedBox(height: 12),
        const Text(
          'Langkah membuat paket',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        const Text(
          '1. Rekam/siapkan klip audio untuk sapaan saat intercom tersambung, '
          'mulai perjalanan, ringkasan perjalanan selesai, semua respons GPS '
          'wajib, angka 0–20 dan 30–90, serta kata hundred, thousand, point, '
          'hour, hours, minute, minutes.\n'
          '2. Respons boleh berisi beberapa varian (maks 20). Setiap varian '
          'memiliki "audio" berupa satu path atau daftar path/token, mis. '
          '["audio/prefix.mp3", "@speed", "audio/kmh.mp3"].\n'
          '3. Token yang tersedia: @speed, @limit, @distanceKm, @totalKm, '
          '@markerDistanceM, @periodicKm, @periodicMinutes, @avgSpeed, '
          '@maxSpeed, @duration.\n'
          '4. Semua path audio relatif terhadap root arsip, tanpa awalan /, '
          'tanpa ../, dan memakai / sebagai pemisah.\n'
          '5. Batas: 8 MB per klip, 50 MB per paket, manifest maks 2 MB. '
          'Hanya format mp3, ogg, opus, wav, m4a, aac.\n'
          '6. Kompres manifest.json + folder audio menjadi ZIP (manifest di '
          'root, bukan di dalam folder), lalu ubah ekstensi ke .dsvoice.\n'
          '7. Pilih Impor Paket Suara (.dsvoice). Jika valid, paket langsung '
          'dipasang dan diaktifkan; tidak ada fallback ke paket lain.',
          style: TextStyle(fontSize: 12, height: 1.45),
        ),
        const SizedBox(height: 12),
        const Text(
          'Kunci respons wajib',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        _CodeBlock(
          background: codeBg,
          text: kRequiredVoiceResponseKeys.join('\n'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Kunci opsional (tersedia di template lengkap)',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        _CodeBlock(
          background: codeBg,
          text: kOptionalVoiceResponseKeys.join('\n'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Contoh manifest.json',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              'schemaVersion $kVoicePackSchemaVersion',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.muteOf(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 260),
          decoration: BoxDecoration(
            color: codeBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppTheme.lineOf(context).withValues(alpha: 0.6),
            ),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              manifestText,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 10,
                height: 1.35,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Tips: ekspor template lewat tombol Ekspor Template, ganti klip '
          'audionya, lalu ubah id dan name di manifest.json sebelum impor.',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.35,
            color: AppTheme.muteOf(context),
          ),
        ),
      ],
    );
  }
}

class _CodeBlock extends StatelessWidget {
  final String text;
  final Color background;

  const _CodeBlock({required this.text, required this.background});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SelectableText(
        text,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 10.5,
          height: 1.35,
        ),
      ),
    );
  }
}
