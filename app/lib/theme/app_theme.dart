import 'package:features_bookmarks/features_bookmarks.dart'
    show BookmarkPalette;
import 'package:material_ui/material_ui.dart';

/// Bundled UI family (Inter).
const sansFamily = 'Inter';

/// Bundled brand and headline family (Roboto Flex).
const headlineFamily = 'RobotoFlex';

/// Text styles of the design that the Material roles do not name. Colours
/// are inherited from the text theme; override per use (for example from
/// [BookmarkPalette]).
extension AppTextStyles on TextTheme {
  /// Card title: headline 17/22, semi-bold.
  TextStyle get cardTitle =>
      _font(headlineFamily, 17, 22, FontWeight.w600, base: titleLarge);

  /// Card subtitle and author line: sans 13/18, upright.
  TextStyle get cardSubtitle =>
      _font(sansFamily, 13, 18, FontWeight.w400, base: bodyMedium);

  /// Meta line: sans 12/16, medium.
  TextStyle get meta =>
      _font(sansFamily, 12, 16, FontWeight.w500, base: labelMedium);

  /// Brand wordmark: headline 20/28, semi-bold.
  TextStyle get brand =>
      _font(headlineFamily, 20, 28, FontWeight.w600, base: titleLarge);
}

TextStyle _font(
  String family,
  double size,
  double height,
  FontWeight weight, {
  TextStyle? base,
}) => (base ?? const TextStyle()).copyWith(
  fontFamily: family,
  fontFamilyFallback: const ['sans-serif'],
  fontSize: size,
  height: height / size,
  fontWeight: weight,
  fontStyle: FontStyle.normal,
  fontVariations: [FontVariation.weight(weight.value.toDouble())],
);

/// App theme: the indigo Material 3 design (light and dark), Inter for UI
/// text, Roboto Flex for the brand and headlines, and the bookmark palette.
abstract final class AppTheme {
  static const _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF37437A),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFF4F5B93),
    onPrimaryContainer: Color(0xFFD0D6FF),
    primaryFixed: Color(0xFFDDE1FF),
    onPrimaryFixed: Color(0xFF07164C),
    primaryFixedDim: Color(0xFFB8C3FF),
    secondary: Color(0xFF5C5D71),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFDEDEF5),
    onSecondaryContainer: Color(0xFF606175),
    tertiary: Color(0xFF613B4E),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFF7B5266),
    onTertiaryContainer: Color(0xFFFFCAE1),
    tertiaryFixed: Color(0xFFFFD8E8),
    tertiaryFixedDim: Color(0xFFECB8CF),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF93000A),
    surface: Color(0xFFFBF8FD),
    onSurface: Color(0xFF1B1B1F),
    onSurfaceVariant: Color(0xFF45464F),
    outline: Color(0xFF767680),
    outlineVariant: Color(0xFFC6C5D1),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF303034),
    onInverseSurface: Color(0xFFF2F0F4),
    inversePrimary: Color(0xFFB8C3FF),
    surfaceTint: Color(0xFF4F5B93),
    surfaceDim: Color(0xFFDBD9DD),
    surfaceBright: Color(0xFFFBF8FD),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF5F3F7),
    surfaceContainer: Color(0xFFF0EDF1),
    surfaceContainerHigh: Color(0xFFEAE7EC),
    surfaceContainerHighest: Color(0xFFE4E1E6),
  );

  static const _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFDEE0FF),
    onPrimary: Color(0xFF232C5E),
    primaryContainer: Color(0xFFBAC3FF),
    onPrimaryContainer: Color(0xFF464F83),
    primaryFixed: Color(0xFFDEE0FF),
    onPrimaryFixed: Color(0xFF0C1649),
    primaryFixedDim: Color(0xFFBAC3FF),
    secondary: Color(0xFFD0BCFF),
    onSecondary: Color(0xFF37265E),
    secondaryContainer: Color(0xFF503F79),
    onSecondaryContainer: Color(0xFFC2AEF0),
    tertiary: Color(0xFFDDE0FF),
    onTertiary: Color(0xFF202C62),
    tertiaryContainer: Color(0xFFB8C3FF),
    onTertiaryContainer: Color(0xFF434F86),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF111318),
    onSurface: Color(0xFFE2E2E9),
    onSurfaceVariant: Color(0xFFC6C5D0),
    outline: Color(0xFF90909A),
    outlineVariant: Color(0xFF46464F),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFE2E2E9),
    onInverseSurface: Color(0xFF2E3036),
    inversePrimary: Color(0xFF525B90),
    surfaceTint: Color(0xFFBAC3FF),
    surfaceDim: Color(0xFF111318),
    surfaceBright: Color(0xFF37393F),
    surfaceContainerLowest: Color(0xFF0C0E13),
    surfaceContainerLow: Color(0xFF1A1B21),
    surfaceContainer: Color(0xFF1E2025),
    surfaceContainerHigh: Color(0xFF282A2F),
    surfaceContainerHighest: Color(0xFF33353A),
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
    TextStyle? headline(TextStyle? s) => s?.copyWith(
      fontFamily: headlineFamily,
      fontFamilyFallback: const ['sans-serif'],
      fontWeight: FontWeight.w600,
      fontVariations: const [FontVariation.weight(600)],
    );
    return base.copyWith(
      displayLarge: headline(base.displayLarge),
      displayMedium: headline(base.displayMedium),
      displaySmall: headline(base.displaySmall),
      headlineLarge: headline(base.headlineLarge),
      headlineMedium: headline(base.headlineMedium),
      headlineSmall: headline(base.headlineSmall),
      titleLarge: headline(base.titleLarge),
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
    // Hover/press: the primary container in light, a lighter primary in
    // dark.
    final hover = dark ? const Color(0xFFF0F0FF) : scheme.primaryContainer;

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
        backgroundColor: palette.fabBackground,
        foregroundColor: palette.fabForeground,
        elevation: 4,
        focusElevation: 4,
        hoverElevation: 6,
        highlightElevation: 2,
        shape: stadium,
        extendedTextStyle: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          fontVariations: const [FontVariation.weight(700)],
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
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: palette.snackbarBorder.a == 0
              ? BorderSide.none
              : BorderSide(color: palette.snackbarBorder),
        ),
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
        backgroundColor: palette.navBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? palette.navSelected
                : palette.navUnselected,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(
            fontSize: 11,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? palette.navSelected
                : palette.navUnselected,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.filterUnselected.background,
        selectedColor: palette.filterSelected.background,
        checkmarkColor: palette.filterSelected.iconColor,
        side: BorderSide(color: palette.filterUnselected.border),
        shape: stadium,
        labelStyle: text.labelLarge?.copyWith(
          fontSize: 12,
          color: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? palette.filterSelected.foreground
                : palette.filterUnselected.foreground,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.cardBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: palette.cardBorder.a == 0
              ? BorderSide.none
              : BorderSide(color: palette.cardBorder),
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
        border: _inputBorder(scheme.outlineVariant),
        enabledBorder: _inputBorder(scheme.outlineVariant),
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
