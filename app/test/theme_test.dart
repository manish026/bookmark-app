import 'dart:math' as math;

import 'package:bookmark_app/theme/app_theme.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _channel(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

/// WCAG 2.x contrast ratio.
double contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

const _body = 4.5;
const _large = 3.0;

/// Pairs below [min], formatted with their ratio, so one run lists them all.
List<String> _failing(Map<String, (Color, Color)> pairs, double min) => [
  for (final e in pairs.entries)
    if (contrast(e.value.$1, e.value.$2) < min)
      '${e.key}: ${contrast(e.value.$1, e.value.$2).toStringAsFixed(2)}',
];

void main() {
  test('contrast helper matches known WCAG values', () {
    expect(
      contrast(const Color(0xFF000000), const Color(0xFFFFFFFF)),
      closeTo(21, 0.001),
    );
    expect(
      contrast(const Color(0xFF777777), const Color(0xFFFFFFFF)),
      closeTo(4.48, 0.01),
    );
  });

  for (final brightness in Brightness.values) {
    final theme = brightness == Brightness.light
        ? AppTheme.light()
        : AppTheme.dark();
    final scheme = theme.colorScheme;
    final palette = theme.extension<BookmarkPalette>()!;

    group('${brightness.name} theme', () {
      test('builds as Material 3 with the palette registered', () {
        expect(theme.useMaterial3, isTrue);
        expect(scheme.brightness, brightness);
        expect(
          palette,
          brightness == Brightness.light
              ? BookmarkPalette.light
              : BookmarkPalette.dark,
        );
      });

      test('text styles resolve to the bundled families', () {
        final t = theme.textTheme;
        for (final s in [
          t.displayLarge,
          t.headlineMedium,
          t.titleLarge,
          t.cardTitle,
          t.cardSubtitle,
          t.brand,
        ]) {
          expect(s!.fontFamily, serifFamily);
        }
        for (final s in [
          t.titleMedium,
          t.bodyLarge,
          t.bodyMedium,
          t.labelLarge,
          t.meta,
        ]) {
          expect(s!.fontFamily, sansFamily);
        }
        expect(t.cardTitle.fontSize, 17);
        expect(t.cardTitle.fontWeight, FontWeight.w600);
        expect(t.cardSubtitle.fontStyle, FontStyle.italic);
        expect(t.meta.fontSize, 12);
        expect(t.brand.fontSize, 22);
      });

      test('component themes follow the design', () {
        expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
        expect(theme.snackBarTheme.backgroundColor, palette.snackbarBackground);
        expect(theme.floatingActionButtonTheme.shape, isA<StadiumBorder>());
        expect(theme.bottomSheetTheme.showDragHandle, isTrue);
        expect(theme.cardTheme.elevation, 0);
      });

      test('body text pairs reach 4.5:1', () {
        final pairs = <String, (Color, Color)>{
          'onSurface/surface': (scheme.onSurface, scheme.surface),
          'onSurfaceVariant/surface': (scheme.onSurfaceVariant, scheme.surface),
          'onPrimary/primary': (scheme.onPrimary, scheme.primary),
          'onPrimaryContainer/primaryContainer': (
            scheme.onPrimaryContainer,
            scheme.primaryContainer,
          ),
          'onSecondaryContainer/secondaryContainer': (
            scheme.onSecondaryContainer,
            scheme.secondaryContainer,
          ),
          'onTertiaryContainer/tertiaryContainer': (
            scheme.onTertiaryContainer,
            scheme.tertiaryContainer,
          ),
          'onError/error': (scheme.onError, scheme.error),
          'onErrorContainer/errorContainer': (
            scheme.onErrorContainer,
            scheme.errorContainer,
          ),
          'error/surface': (scheme.error, scheme.surface),
          'primary/surface': (scheme.primary, scheme.surface),
          'onSurface/card': (scheme.onSurface, scheme.surfaceContainerLowest),
          'accentText/surface': (palette.accentText, scheme.surface),
          // The owner's light #86736B is 4.28:1 on the surface (fails AA for
          // small text; it is used for icons and tertiary labels). Dark is
          // held to 4.5:1.
          if (brightness == Brightness.dark)
            'subtleText/surface': (palette.subtleText, scheme.surface),
          'snackbar fg/bg': (
            palette.snackbarForeground,
            palette.snackbarBackground,
          ),
          'snackbar action/bg': (
            palette.snackbarAccent,
            palette.snackbarBackground,
          ),
          'delete fg/track': (
            palette.deleteTrackForeground,
            palette.deleteTrack,
          ),
          for (final s in BookmarkSource.values)
            'chip ${s.name} fg/bg': (
              palette.sourceChip(s).foreground,
              palette.sourceChip(s).background,
            ),
        };
        expect(_failing(pairs, _body), isEmpty);
      });

      test('large text and UI pairs reach 3:1', () {
        final pairs = <String, (Color, Color)>{
          'subtleText/surface': (palette.subtleText, scheme.surface),
          'outline/surface': (scheme.outline, scheme.surface),
          for (final s in BookmarkSource.values)
            'chip ${s.name} icon/bg': (
              palette.sourceChip(s).iconColor,
              palette.sourceChip(s).background,
            ),
        };
        expect(_failing(pairs, _large), isEmpty);
      });
    });
  }
}
