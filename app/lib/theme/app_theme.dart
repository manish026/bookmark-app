import 'package:features_bookmarks/features_bookmarks.dart'
    show BookmarkPalette;
import 'package:material_ui/material_ui.dart';

/// Bundled serif family (Newsreader).
const serifFamily = 'Newsreader';

/// Bundled sans family (Roboto Flex).
const sansFamily = 'RobotoFlex';

/// Text styles of the design that the Material roles do not name. Colours
/// are inherited from the text theme; override per use (for example the
/// subtitle's accent colour from [BookmarkPalette]).
extension AppTextStyles on TextTheme {
  /// Card title: serif 17/22, semi-bold.
  TextStyle get cardTitle => _serif(17, 22, FontWeight.w600, base: titleLarge);

  /// Card subtitle and author line: italic serif 13/18.
  TextStyle get cardSubtitle => _serif(
    13,
    18,
    FontWeight.w400,
    base: bodyMedium,
  ).copyWith(fontStyle: FontStyle.italic);

  /// Meta line: sans 12/16.
  TextStyle get meta => _sans(12, 16, FontWeight.w400, base: labelMedium);

  /// Brand wordmark: serif 22, semi-bold.
  TextStyle get brand => _serif(22, 28, FontWeight.w600, base: titleLarge);
}

TextStyle _serif(
  double size,
  double height,
  FontWeight weight, {
  TextStyle? base,
}) => (base ?? const TextStyle()).copyWith(
  fontFamily: serifFamily,
  fontFamilyFallback: const ['serif'],
  fontSize: size,
  height: height / size,
  fontWeight: weight,
  fontVariations: [FontVariation.weight(weight.value.toDouble())],
  letterSpacing: 0,
);

TextStyle _sans(
  double size,
  double height,
  FontWeight weight, {
  TextStyle? base,
}) => (base ?? const TextStyle()).copyWith(
  fontFamily: sansFamily,
  fontFamilyFallback: const ['sans-serif'],
  fontSize: size,
  height: height / size,
  fontWeight: weight,
  fontVariations: [FontVariation.weight(weight.value.toDouble())],
);

/// App theme: warm terracotta Material 3, bundled fonts, bookmark palette.
abstract final class AppTheme {
  static const _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF9E5A38),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFFFDBC7),
    onPrimaryContainer: Color(0xFF713617),
    secondary: Color(0xFF77574A),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFFFDBCD),
    onSecondaryContainer: Color(0xFF2C1509),
    tertiary: Color(0xFF54634D),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFD7E7CF),
    onTertiaryContainer: Color(0xFF3C4B38),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF93000A),
    surface: Color(0xFFFFF8F6),
    onSurface: Color(0xFF211A18),
    onSurfaceVariant: Color(0xFF53433C),
    outline: Color(0xFF86736B),
    outlineVariant: Color(0xFFD9C2B9),
    shadow: Color(0xFF7A3F20),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF211A18),
    onInverseSurface: Color(0xFFFFF8F6),
    inversePrimary: Color(0xFFFFB694),
    surfaceTint: Color(0xFF9E5A38),
    surfaceDim: Color(0xFFE7D6D1),
    surfaceBright: Color(0xFFFFF8F6),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFFFF1ED),
    surfaceContainer: Color(0xFFF8EAE5),
    surfaceContainerHigh: Color(0xFFEDE0DC),
    surfaceContainerHighest: Color(0xFFE7D9D5),
  );

  static const _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFFFB694),
    onPrimary: Color(0xFF4B2810),
    primaryContainer: Color(0xFF814323),
    onPrimaryContainer: Color(0xFFFFDBC7),
    secondary: Color(0xFFE6BEAF),
    onSecondary: Color(0xFF442A1F),
    secondaryContainer: Color(0xFF5D4034),
    onSecondaryContainer: Color(0xFFFFDBCD),
    tertiary: Color(0xFFBBCBB3),
    onTertiary: Color(0xFF263422),
    tertiaryContainer: Color(0xFF3C4B38),
    onTertiaryContainer: Color(0xFFD7E7CF),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF1A1210),
    onSurface: Color(0xFFF0DFDA),
    onSurfaceVariant: Color(0xFFD8C2B9),
    outline: Color(0xFFA08D85),
    outlineVariant: Color(0xFF53433C),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFF0DFDA),
    onInverseSurface: Color(0xFF382E2B),
    inversePrimary: Color(0xFF9E5A38),
    surfaceTint: Color(0xFFFFB694),
    surfaceDim: Color(0xFF1A1210),
    surfaceBright: Color(0xFF42373A),
    surfaceContainerLowest: Color(0xFF140C0A),
    surfaceContainerLow: Color(0xFF211A18),
    surfaceContainer: Color(0xFF261E1C),
    surfaceContainerHigh: Color(0xFF302826),
    surfaceContainerHighest: Color(0xFF3B3330),
  );

  /// Light theme.
  static ThemeData light() => _build(_lightScheme, BookmarkPalette.light);

  /// Dark theme.
  static ThemeData dark() => _build(_darkScheme, BookmarkPalette.dark);

  static TextTheme _textTheme(ColorScheme scheme) {
    final base = ThemeData(brightness: scheme.brightness, useMaterial3: true)
        .textTheme
        .apply(
          fontFamily: sansFamily,
          displayColor: scheme.onSurface,
          bodyColor: scheme.onSurface,
        );
    TextStyle? sans(TextStyle? s) => s?.copyWith(
      fontFamilyFallback: const ['sans-serif'],
      fontVariations: [
        FontVariation.weight(
          (s.fontWeight ?? FontWeight.w400).value.toDouble(),
        ),
      ],
    );
    TextStyle? serif(TextStyle? s, FontWeight w) => s?.copyWith(
      fontFamily: serifFamily,
      fontFamilyFallback: const ['serif'],
      fontWeight: w,
      fontVariations: [FontVariation.weight(w.value.toDouble())],
    );
    return base.copyWith(
      displayLarge: serif(base.displayLarge, FontWeight.w600),
      displayMedium: serif(base.displayMedium, FontWeight.w600),
      displaySmall: serif(base.displaySmall, FontWeight.w600),
      headlineLarge: serif(base.headlineLarge, FontWeight.w600),
      headlineMedium: serif(base.headlineMedium, FontWeight.w600),
      headlineSmall: serif(base.headlineSmall, FontWeight.w600),
      titleLarge: serif(base.titleLarge, FontWeight.w600),
      titleMedium: sans(base.titleMedium),
      titleSmall: sans(base.titleSmall),
      bodyLarge: sans(base.bodyLarge),
      bodyMedium: sans(base.bodyMedium),
      bodySmall: sans(base.bodySmall),
      labelLarge: sans(base.labelLarge),
      labelMedium: sans(base.labelMedium),
      labelSmall: sans(base.labelSmall),
    );
  }

  static ThemeData _build(ColorScheme scheme, BookmarkPalette palette) {
    final dark = scheme.brightness == Brightness.dark;
    final text = _textTheme(scheme);
    const stadium = StadiumBorder();
    final hover = dark ? const Color(0xFFFFCBB0) : const Color(0xFF814323);

    ButtonStyle filled({double elevation = 0}) => ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? scheme.onSurface.withValues(alpha: 0.12)
            : s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed)
            ? hover
            : scheme.primary,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? scheme.onSurface.withValues(alpha: 0.38)
            : scheme.onPrimary,
      ),
      elevation: WidgetStatePropertyAll(elevation),
      shadowColor: WidgetStatePropertyAll(scheme.shadow),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: const WidgetStatePropertyAll(stadium),
      minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
      textStyle: WidgetStatePropertyAll(
        text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      fontFamily: sansFamily,
      fontFamilyFallback: const ['sans-serif'],
      textTheme: text,
      extensions: [palette],
      filledButtonTheme: FilledButtonThemeData(style: filled()),
      elevatedButtonTheme: ElevatedButtonThemeData(style: filled()),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          shape: stadium,
          minimumSize: const Size(64, 48),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: palette.cardBorderHover),
          shape: stadium,
          minimumSize: const Size(64, 48),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 4,
        focusElevation: 4,
        hoverElevation: 6,
        highlightElevation: 2,
        shape: stadium,
        extendedTextStyle: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.snackbarBackground,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: palette.snackbarForeground,
        ),
        actionTextColor: palette.snackbarAccent,
        closeIconColor: palette.snackbarForeground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        modalBackgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface.withValues(alpha: 0.95),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? scheme.primary
                : palette.subtleText,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelMedium?.copyWith(
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? scheme.primary
                : palette.subtleText,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        selectedColor: scheme.primary,
        checkmarkColor: scheme.onPrimary,
        side: BorderSide(color: palette.cardBorder),
        shape: stadium,
        labelStyle: text.labelLarge?.copyWith(
          color: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? scheme.onPrimary
                : scheme.onSurface,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.cardBorder),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: text.brand.copyWith(color: scheme.onSurface),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.mutedFill,
        border: _inputBorder(palette.cardBorder),
        enabledBorder: _inputBorder(palette.cardBorder),
        focusedBorder: _inputBorder(scheme.primary, width: 2),
        errorBorder: _inputBorder(scheme.error),
        focusedErrorBorder: _inputBorder(scheme.error, width: 2),
        hintStyle: TextStyle(color: palette.subtleText),
      ),
    );
  }

  static OutlineInputBorder _inputBorder(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
}
