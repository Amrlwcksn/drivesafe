import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'providers/marker_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/trip_provider.dart';
import 'providers/voice_pack_provider.dart';
import 'screens/main_screen.dart';
import 'services/database_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final themeProvider = ThemeProvider(autoLoad: false);
  final settingsProvider = SettingsProvider();
  final markerProvider = MarkerProvider(DatabaseService.instance);
  final voicePackProvider = VoicePackProvider();
  await Future.wait([
    themeProvider.load(),
    settingsProvider.load(),
    markerProvider.load(),
    voicePackProvider.initialize(),
  ]);
  final tripProvider = TripProvider(
    settings: settingsProvider,
    markerProvider: markerProvider,
    voicePacks: voicePackProvider,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: themeProvider),
        ChangeNotifierProvider.value(value: settingsProvider),
        ChangeNotifierProvider.value(value: markerProvider),
        ChangeNotifierProvider.value(value: voicePackProvider),
        ChangeNotifierProvider.value(value: tripProvider),
      ],
      child: const DrivesafeApp(),
    ),
  );
}

class DrivesafeApp extends StatelessWidget {
  const DrivesafeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return MaterialApp(
          title: 'DriveSafe',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeProvider.themeMode,
          home: const MainScreen(),
        );
      },
    );
  }
}
