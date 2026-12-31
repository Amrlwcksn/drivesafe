import 'package:material_ui/material_ui.dart';

class AppTheme {
  // iOS System Colors
  static const Color iosBlue = Color(0xFF007AFF);
  static const Color iosGrey = Color(0xFF8E8E93);
  static const Color iosLightGrey = Color(0xFFF2F2F4);
  static const Color iosGreen = Color(0xFF34C759);
  static const Color iosOrange = Color(0xFFFF9500);
  static const Color iosRed = Color(0xFFFF3B30);

  // Neutral palette inspired by the Trail Recorder liquid-glass viewer.
  static const Color lightInk = Color(0xFF1D1D1F);
  static const Color lightMute = Color(0xFF6E6E73);
  static const Color lightLine = Color(0xFFDCDCE0);
  static const Color lightSoft = Color(0xFFF2F2F4);
  static const Color darkInk = Color(0xFFF5F5F7);
  static const Color darkMute = Color(0xFFA1A1A6);
  static const Color darkLine = Color(0xFF48484A);
  static const Color darkSoft = Color(0xFF1C1C1E);

  static Color inkOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkInk : lightInk;

  static Color muteOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkMute : lightMute;

  static Color lineOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkLine : lightLine;

  static Color softOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkSoft : lightSoft;

  static Color cardOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF2C2C2E)
      : Colors.white;

  static Color glassOf(BuildContext context, {double opacity = 0.72}) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF1C1C1E).withValues(alpha: opacity)
      : Colors.white.withValues(alpha: opacity);

  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: iosBlue,
      primary: iosBlue,
      secondary: iosBlue,
      surface: Colors.white,
      onSurface: lightInk,
      error: iosRed,
    ),
    scaffoldBackgroundColor: Colors.transparent,
    dividerColor: lightLine,
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      color: Colors.white.withValues(alpha: 0.82),
    ),
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      foregroundColor: lightInk,
      titleTextStyle: TextStyle(
        color: lightInk,
        fontSize: 18,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
    ),
    textTheme: ThemeData.light().textTheme.apply(
      bodyColor: lightInk,
      displayColor: lightInk,
    ),
    iconTheme: const IconThemeData(color: lightInk),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.72),
      labelStyle: const TextStyle(color: lightMute, fontSize: 13),
      hintStyle: TextStyle(color: lightMute.withValues(alpha: 0.65)),
      helperStyle: const TextStyle(color: lightMute, fontSize: 11),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: lightLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: lightLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: iosBlue, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: iosRed),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: iosBlue,
      inactiveTrackColor: lightLine,
      thumbColor: Colors.white,
      overlayColor: Color(0x1F007AFF),
      trackHeight: 4,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 9, elevation: 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        backgroundColor: iosBlue,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: lightInk,
        side: const BorderSide(color: lightLine),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: iosBlue,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: lightInk,
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.white
            : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? iosGreen
            : lightLine,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      backgroundColor: Colors.white.withValues(alpha: 0.9),
      indicatorColor: iosBlue.withValues(alpha: 0.12),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: iosBlue,
      unselectedLabelColor: lightMute,
      indicatorSize: TabBarIndicatorSize.label,
    ),
  );

  static final ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: iosBlue,
      brightness: Brightness.dark,
      primary: Color(0xFF0A84FF),
      secondary: Color(0xFF0A84FF),
      surface: const Color(0xFF1C1C1E),
      onSurface: darkInk,
      error: iosRed,
    ),
    scaffoldBackgroundColor: Colors.transparent,
    dividerColor: darkLine,
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      color: const Color(0xFF1C1C1E).withValues(alpha: 0.78),
    ),
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      foregroundColor: darkInk,
      titleTextStyle: TextStyle(
        color: darkInk,
        fontSize: 18,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
    ),
    textTheme: ThemeData.dark().textTheme.apply(
      bodyColor: darkInk,
      displayColor: darkInk,
    ),
    iconTheme: const IconThemeData(color: darkInk),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF2C2C2E).withValues(alpha: 0.72),
      labelStyle: const TextStyle(color: darkMute, fontSize: 13),
      hintStyle: TextStyle(color: darkMute.withValues(alpha: 0.65)),
      helperStyle: const TextStyle(color: darkMute, fontSize: 11),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: darkLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: darkLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF0A84FF), width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: iosRed),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Color(0xFF0A84FF),
      inactiveTrackColor: darkLine,
      thumbColor: Colors.white,
      overlayColor: Color(0x240A84FF),
      trackHeight: 4,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 9, elevation: 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        backgroundColor: const Color(0xFF0A84FF),
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: darkInk,
        side: const BorderSide(color: darkLine),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: const Color(0xFF0A84FF),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF2C2C2E),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(0xFF2C2C2E),
      contentTextStyle: TextStyle(
        color: darkInk,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? iosGreen
            : darkLine,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      backgroundColor: const Color(0xFF000000).withValues(alpha: 0.9),
      indicatorColor: const Color(0xFF0A84FF).withValues(alpha: 0.18),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Color(0xFF0A84FF),
      unselectedLabelColor: darkMute,
      indicatorSize: TabBarIndicatorSize.label,
    ),
  );

  // Gradients — soft neutral liquid-glass canvas.
  static const LinearGradient lightBackgroundGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFF7F7FA), Color(0xFFF2F2F4), Color(0xFFE9EDF5)],
  );

  static const LinearGradient darkBackgroundGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF000000), Color(0xFF10131B), Color(0xFF1C1C1E)],
  );

  static BoxDecoration getScaffoldDecoration(BuildContext context) {
    return BoxDecoration(
      gradient: Theme.of(context).brightness == Brightness.dark
          ? darkBackgroundGradient
          : lightBackgroundGradient,
    );
  }
}
