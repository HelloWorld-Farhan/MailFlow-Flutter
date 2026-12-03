import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/storage_service.dart';

class AppTheme {
  static final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
  static final ValueNotifier<bool> liquidGlassNotifier = ValueNotifier<bool>(false);
  static final ValueNotifier<Color?> customColorNotifier = ValueNotifier<Color?>(null);
  static final ValueNotifier<double> glassOpacityNotifier = ValueNotifier<double>(0.72);
  static final ValueNotifier<double> blurIntensityNotifier = ValueNotifier<double>(8.0);

  static const List<({String name, Color color})> suggestedColors = [
    (name: 'Vivid Blue', color: Color(0xFF2563EB)),
    (name: 'Apple Indigo', color: Color(0xFF585CE5)),
    (name: 'Ocean Teal', color: Color(0xFF0EA5E9)),
    (name: 'Royal Purple', color: Color(0xFF8B5CF6)),
    (name: 'Emerald', color: Color(0xFF10B981)),
    (name: 'Sunset Coral', color: Color(0xFFF97316)),
    (name: 'Rose Pink', color: Color(0xFFEC4899)),
    (name: 'Amber Gold', color: Color(0xFFF59E0B)),
  ];

  static Color? parseHexColor(String raw) {
    final clean = raw.trim().replaceFirst('#', '').toUpperCase();
    if (!RegExp(r'^([0-9A-F]{6}|[0-9A-F]{8})$').hasMatch(clean)) return null;
    final value = int.parse(clean.length == 6 ? 'FF$clean' : clean, radix: 16);
    return Color(value);
  }

  static String formatHexColor(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Future<void> loadThemeMode() async {
    themeModeNotifier.value = await StorageService.getThemeMode();
    liquidGlassNotifier.value = await StorageService.getLiquidGlass();
    final hex = await StorageService.getCustomAccentHex();
    customColorNotifier.value = hex != null ? parseHexColor(hex) : null;
    glassOpacityNotifier.value = await StorageService.getGlassOpacity();
    blurIntensityNotifier.value = await StorageService.getGlassBlur();
  }

  static Future<void> setThemeMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    await StorageService.saveThemeMode(mode);
  }

  static Future<void> resetToStandardTheme(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    liquidGlassNotifier.value = false;
    customColorNotifier.value = null;
    glassOpacityNotifier.value = 0.72;
    blurIntensityNotifier.value = 8.0;
    await Future.wait([
      StorageService.saveThemeMode(mode),
      StorageService.saveLiquidGlass(false),
      StorageService.saveCustomAccentHex(null),
      StorageService.saveGlassOpacity(0.72),
      StorageService.saveGlassBlur(8.0),
    ]);
  }

  static Future<void> applyCustomization({
    ThemeMode? mode,
    required bool liquidGlass,
    Color? customColor,
    double? glassOpacity,
    double? blurIntensity,
  }) async {
    if (mode != null) themeModeNotifier.value = mode;
    liquidGlassNotifier.value = liquidGlass;
    customColorNotifier.value = customColor;
    if (glassOpacity != null) {
      glassOpacityNotifier.value = glassOpacity.clamp(0.15, 0.95);
    }
    if (blurIntensity != null) {
      blurIntensityNotifier.value = blurIntensity.clamp(0.0, 18.0);
    }
    await Future.wait([
      if (mode != null) StorageService.saveThemeMode(mode),
      StorageService.saveLiquidGlass(liquidGlass),
      StorageService.saveCustomAccentHex(customColor != null ? formatHexColor(customColor) : null),
      if (glassOpacity != null) StorageService.saveGlassOpacity(glassOpacity),
      if (blurIntensity != null) StorageService.saveGlassBlur(blurIntensity),
    ]);
  }

  // ── Fresh White + Vivid Blue palette ────────────────────────────────────
  static const Color primaryBlue  = Color(0xFF2563EB); // Vivid Blue
  static const Color lightBlue    = Color(0xFF60A5FA); // Soft Blue
  static const Color accentBlue   = Color(0xFF0EA5E9); // Sky Blue
  static const Color successGreen = Color(0xFF10B981); // Emerald
  static const Color warningAmber = Color(0xFFF59E0B); // Amber
  static const Color errorRed     = Color(0xFFEF4444); // Red

  static const Color bgWhite      = Color(0xFFFFFFFF); // Pure White
  static const Color bgSurface    = Color(0xFFF0F7FF); // Blue-tint white
  static const Color bgCard       = Color(0xFFFFFFFF); // White card
  static const Color bgInput      = Color(0xFFF4F8FF); // Input fill

  static const Color textDark     = Color(0xFF1E293B); // Slate 800
  static const Color textMid      = Color(0xFF64748B); // Slate 500
  static const Color textLight    = Color(0xFF94A3B8); // Slate 400
  static const Color divider      = Color(0xFFE2E8F0); // Slate 200

  // ── Blackberry-Violet + Pure-Black Dark palette ─────────────────────────
  static const Color blackberryCream  = Color(0xFF472A44);
  static const Color midnightViolet   = Color(0xFF3F253C);
  static const Color midnightViolet2  = Color(0xFF372135);
  static const Color midnightViolet3  = Color(0xFF2F1C2D);
  static const Color midnightViolet4  = Color(0xFF271726);
  static const Color coffeeBean       = Color(0xFF20131E);
  static const Color coffeeBean2      = Color(0xFF180E17);
  static const Color coffeeBean3      = Color(0xFF10090F);
  static const Color darkBlack        = Color(0xFF080508);

  static const Color darkBg       = Color(0xFF000000);
  static const Color darkSurface  = coffeeBean3;
  static const Color darkCard     = coffeeBean2;
  static const Color darkInput    = coffeeBean;
  static const Color darkText     = Color(0xFFF8F4F8);
  static const Color darkTextMid  = Color(0xFFC7B6C5);
  static const Color darkDivider  = midnightViolet3;

  static bool isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;
  static bool isLiquidGlass(BuildContext context) => liquidGlassNotifier.value;
  static double glassOpacity(BuildContext context) => glassOpacityNotifier.value.clamp(0.15, 0.95);
  static double blurSigma(BuildContext context) => blurIntensityNotifier.value.clamp(0.0, 18.0);
  static bool get hasCustomization => liquidGlassNotifier.value || customColorNotifier.value != null;
  static Color accent(BuildContext context) =>
      customColorNotifier.value ?? (isDark(context) ? lightBlue : primaryBlue);
  static Color primaryAccent(BuildContext context) => customColorNotifier.value ?? primaryBlue;

  static Color scaffoldBg(BuildContext context) => isDark(context) ? darkBg : bgWhite;
  static Color surfaceBg(BuildContext context) {
    final base = isDark(context) ? darkSurface : bgSurface;
    if (!liquidGlassNotifier.value) return base;
    return base.withValues(alpha: (glassOpacityNotifier.value * 0.88).clamp(0.14, 0.90));
  }
  static Color cardBg(BuildContext context) {
    final base = isDark(context) ? darkCard : bgCard;
    if (!liquidGlassNotifier.value) return base;
    return base.withValues(alpha: glassOpacityNotifier.value.clamp(0.18, 0.94));
  }
  static Color inputBg(BuildContext context) {
    final base = isDark(context) ? darkInput : bgInput;
    if (!liquidGlassNotifier.value) return base;
    return base.withValues(alpha: isDark(context) ? 0.62 : 0.72);
  }
  static Color textPrimary(BuildContext context) => isDark(context) ? darkText : textDark;
  static Color textSecondary(BuildContext context) => isDark(context) ? darkTextMid : textMid;
  static Color border(BuildContext context) {
    if (!liquidGlassNotifier.value) return isDark(context) ? darkDivider : divider;
    return isDark(context)
        ? Colors.white.withValues(alpha: 0.18)
        : Colors.white.withValues(alpha: 0.72);
  }

  static ThemeData get lightTheme => _buildTheme(
        brightness: Brightness.light,
        bg: bgWhite,
        card: liquidGlassNotifier.value ? bgCard.withValues(alpha: 0.76) : bgCard,
        input: liquidGlassNotifier.value ? bgInput.withValues(alpha: 0.72) : bgInput,
        text: textDark,
        subText: textMid,
        borderColor: liquidGlassNotifier.value ? Colors.white.withValues(alpha: 0.72) : divider,
        accent: customColorNotifier.value ?? primaryBlue,
        primary: customColorNotifier.value ?? primaryBlue,
        liquidGlass: liquidGlassNotifier.value,
      );

  static ThemeData get darkTheme => _buildTheme(
        brightness: Brightness.dark,
        bg: darkBg,
        card: liquidGlassNotifier.value ? darkCard.withValues(alpha: 0.68) : darkCard,
        input: liquidGlassNotifier.value ? darkInput.withValues(alpha: 0.62) : darkInput,
        text: darkText,
        subText: darkTextMid,
        borderColor: liquidGlassNotifier.value ? Colors.white.withValues(alpha: 0.18) : darkDivider,
        accent: customColorNotifier.value ?? lightBlue,
        primary: customColorNotifier.value ?? primaryBlue,
        liquidGlass: liquidGlassNotifier.value,
      );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color bg,
    required Color card,
    required Color input,
    required Color text,
    required Color subText,
    required Color borderColor,
    required Color accent,
    required Color primary,
    required bool liquidGlass,
  }) {
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      brightness: brightness,
      primaryColor: primary,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: primary,
        onPrimary: Colors.white,
        secondary: accent,
        onSecondary: Colors.white,
        error: errorRed,
        onError: Colors.white,
        surface: card,
        onSurface: text,
      ),
      textTheme: TextTheme(
        displayLarge: TextStyle(color: text, fontWeight: FontWeight.w800, fontFamily: 'Outfit', fontSize: 28),
        displayMedium: TextStyle(color: text, fontWeight: FontWeight.w700, fontFamily: 'Outfit', fontSize: 22),
        titleLarge: TextStyle(color: text, fontWeight: FontWeight.w600, fontFamily: 'Outfit', fontSize: 18),
        titleMedium: TextStyle(color: text, fontWeight: FontWeight.w600, fontFamily: 'Inter', fontSize: 15),
        bodyLarge: TextStyle(color: text, fontFamily: 'Inter', fontSize: 15),
        bodyMedium: TextStyle(color: subText, fontFamily: 'Inter', fontSize: 13),
        labelLarge: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontFamily: 'Inter', fontSize: 15),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(liquidGlass ? 24 : 20),
          side: BorderSide(color: borderColor, width: liquidGlass ? 1.15 : 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(liquidGlass ? 26 : 20),
          side: liquidGlass ? BorderSide(color: borderColor, width: 1.15) : BorderSide.none,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 10 : 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(liquidGlass ? 20 : 16),
          side: BorderSide(color: borderColor),
        ),
        textStyle: TextStyle(color: text, fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w500),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        elevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
        iconTheme: IconThemeData(color: text),
        titleTextStyle: TextStyle(color: text, fontFamily: 'Outfit', fontSize: 20, fontWeight: FontWeight.w700),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: input,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: borderColor)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: borderColor)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: accent, width: 2)),
        hintStyle: TextStyle(color: isDark ? darkTextMid : textLight, fontFamily: 'Inter', fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: liquidGlass
              ? primary.withValues(alpha: glassOpacityNotifier.value.clamp(0.18, 0.94))
              : primary,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(liquidGlass ? 22 : 14),
            side: liquidGlass ? BorderSide(color: Colors.white.withValues(alpha: 0.42), width: 1.15) : BorderSide.none,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: liquidGlass ? primary.withValues(alpha: 0.90) : primary,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(liquidGlass ? 20 : 16),
          side: liquidGlass ? BorderSide(color: Colors.white.withValues(alpha: 0.30), width: 1) : BorderSide.none,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: primary,
        labelColor: primary,
        unselectedLabelColor: subText,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : null),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          side: BorderSide(color: accent),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      dividerColor: borderColor,
      iconTheme: IconThemeData(color: subText),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
    );
  }

  /// Displays a floating SnackBar styled to match the active Light/Dark app theme.
  static void showThemedSnackBar(
    BuildContext context,
    String message, {
    IconData icon = Icons.check_circle_rounded,
    Color? accentColor,
    Duration duration = const Duration(seconds: 2),
  }) {
    final clr = accentColor ?? accent(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: cardBg(context),
          elevation: 6,
          duration: duration,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: clr.withValues(alpha: 0.45)),
          ),
          content: Row(
            children: [
              Icon(icon, size: 18, color: clr),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: textPrimary(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }
}
