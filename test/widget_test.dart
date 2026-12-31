import 'package:drivesafe/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:drivesafe/providers/marker_provider.dart';
import 'package:drivesafe/providers/settings_provider.dart';
import 'package:drivesafe/providers/theme_provider.dart';
import 'package:drivesafe/providers/trip_provider.dart';
import 'package:drivesafe/providers/voice_pack_provider.dart';
import 'package:drivesafe/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Layar utama menampilkan 4 tab dan layar berkendara', (
    WidgetTester tester,
  ) async {
    final themeProvider = ThemeProvider(autoLoad: false);
    final settingsProvider = SettingsProvider();
    final markerProvider = MarkerProvider(DatabaseService.instance);
    await themeProvider.load();
    await settingsProvider.load();
    await markerProvider.load();
    final voicePackProvider = VoicePackProvider();
    final tripProvider = TripProvider(
      settings: settingsProvider,
      markerProvider: markerProvider,
      voicePacks: voicePackProvider,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: settingsProvider),
          ChangeNotifierProvider.value(value: markerProvider),
          ChangeNotifierProvider.value(value: tripProvider),
          ChangeNotifierProvider.value(value: voicePackProvider),
        ],
        child: const DrivesafeApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Berkendara'), findsWidgets);
    expect(find.text('Perjalanan'), findsOneWidget);
    expect(find.text('Penanda'), findsOneWidget);
    expect(find.text('Pengaturan'), findsOneWidget);
    expect(find.text('Mulai Perjalanan'), findsOneWidget);
    expect(find.text('Tandai Bahaya'), findsOneWidget);
    expect(find.text('Bicara (PTT)'), findsNothing);
    expect(find.text('Jalan'), findsWidgets);

    await tester.tap(find.text('Perjalanan'));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada arsip perjalanan'), findsOneWidget);

    await tester.tap(find.text('Penanda'));
    await tester.pumpAndSettle();
    expect(find.text('Penanda Bahaya'), findsOneWidget);
    expect(find.text('Daftar Penanda'), findsOneWidget);
    expect(find.text('Belum ada penanda bahaya'), findsOneWidget);
    expect(find.text('Satelit'), findsOneWidget);
    expect(find.text('Hybrid'), findsOneWidget);

    await tester.tap(find.text('Pengaturan'));
    await tester.pumpAndSettle();
    expect(find.text('Asisten Suara (Mode A)'), findsNothing);
    expect(find.text('Tes Koneksi SCO & Mic'), findsNothing);
    expect(find.text('Peringatan Berkendara'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Paket Suara'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Paket Suara'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Impor Paket Suara (.dsvoice)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Impor Paket Suara (.dsvoice)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Buat Paket Suara (.dsvoice)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Buat Paket Suara (.dsvoice)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Panduan & Template'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Panduan & Template'), findsOneWidget);
    await tester.tap(find.text('Panduan & Template'));
    await tester.pumpAndSettle();
    expect(find.text('Panduan Paket .dsvoice'), findsOneWidget);
    expect(find.text('Kunci respons wajib'), findsOneWidget);
    expect(find.text('Salin manifest.json'), findsOneWidget);
    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
    expect(find.text('Buat Paket Suara (.dsvoice)'), findsOneWidget);

    tripProvider.dispose();
  });

  testWidgets('Layout responsif berjalan mulus di layar tablet (1024x768)', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final themeProvider = ThemeProvider(autoLoad: false);
    final settingsProvider = SettingsProvider();
    final markerProvider = MarkerProvider(DatabaseService.instance);
    await themeProvider.load();
    await settingsProvider.load();
    await markerProvider.load();
    final voicePackProvider = VoicePackProvider();
    final tripProvider = TripProvider(
      settings: settingsProvider,
      markerProvider: markerProvider,
      voicePacks: voicePackProvider,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: settingsProvider),
          ChangeNotifierProvider.value(value: markerProvider),
          ChangeNotifierProvider.value(value: tripProvider),
          ChangeNotifierProvider.value(value: voicePackProvider),
        ],
        child: const DrivesafeApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Pada tablet, side rail aktif menggantikan bottomNavigationBar.
    expect(
      find.descendant(
        of: find.byType(Scaffold),
        matching: find.byType(Row),
      ),
      findsWidgets,
    );
    await tester.tap(find.text('Perjalanan'));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada arsip perjalanan'), findsOneWidget);

    await tester.tap(find.text('Pengaturan'));
    await tester.pumpAndSettle();
    expect(find.text('Peringatan Berkendara'), findsOneWidget);

    tripProvider.dispose();
  });
}
