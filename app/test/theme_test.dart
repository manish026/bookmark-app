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
          t.brand,
        ]) {
          expect(s!.fontFamily, headlineFamily);
        }
        for (final s in [
          t.titleMedium,
          t.bodyLarge,
          t.bodyMedium,
          t.labelLarge,
          t.cardSubtitle,
          t.meta,
        ]) {
          expect(s!.fontFamily, sansFamily);
        }
        expect(sansFamily, 'Inter');
        expect(headlineFamily, 'RobotoFlex');
        expect(t.cardTitle.fontSize, 17);
        expect(t.cardTitle.height! * 17, closeTo(22, 0.001));
        expect(t.cardTitle.fontWeight, FontWeight.w600);
        expect(t.cardSubtitle.fontSize, 13);
        // Sans only: no italics anywhere in the design.
        expect(t.cardSubtitle.fontStyle, FontStyle.normal);
        expect(t.cardTitle.fontStyle, FontStyle.normal);
        expect(t.meta.fontSize, 12);
        expect(t.meta.fontWeight, FontWeight.w500);
        expect(t.brand.fontSize, 20);
        expect(t.brand.fontWeight, FontWeight.w600);
      });

      test('the scheme is the owner\'s indigo palette', () {
        final light = brightness == Brightness.light;
        expect(scheme.primary, Color(light ? 0xFF37437A : 0xFFDEE0FF));
        expect(scheme.surface, Color(light ? 0xFFFBF8FD : 0xFF111318));
        expect(scheme.onSurface, Color(light ? 0xFF1B1B1F : 0xFFE2E2E9));
        expect(
          scheme.surfaceContainerLow,
          Color(light ? 0xFFF5F3F7 : 0xFF1A1B21),
        );
        expect(
          scheme.secondaryContainer,
          Color(light ? 0xFFDEDEF5 : 0xFF503F79),
        );
        expect(scheme.primaryFixed, Color(light ? 0xFFDDE1FF : 0xFFDEE0FF));
        expect(scheme.inverseSurface, Color(light ? 0xFF303034 : 0xFFE2E2E9));
        expect(theme.scaffoldBackgroundColor, scheme.surface);
        if (light) {
          // Light elements map onto scheme roles.
          expect(palette.cardBackground, scheme.surfaceContainerLow);
          expect(palette.cardBorder.a, 0);
          expect(palette.hairline.a, 0);
          expect(palette.thumbnailRadius, 16);
          expect(palette.badge.background, scheme.secondaryContainer);
          expect(palette.badge.foreground, scheme.onSecondaryContainer);
          expect(palette.filterSelected.background, scheme.primary);
          expect(palette.filterSelected.foreground, scheme.onPrimary);
          expect(palette.favorite, scheme.primary);
          expect(palette.fabBackground, scheme.primaryFixed);
          expect(palette.fabForeground, scheme.onPrimaryFixed);
          expect(palette.snackbarBackground, scheme.inverseSurface);
          expect(palette.snackbarForeground, scheme.onInverseSurface);
          expect(palette.snackbarAccent, scheme.inversePrimary);
          expect(palette.deleteTrack, scheme.errorContainer);
          expect(palette.navIndicator.a, 0);
          expect(palette.avatarBackground, scheme.primary);
        } else {
          expect(palette.cardBackground, const Color(0xFF1E1F26));
          expect(palette.cardBorder, const Color(0xFF2E303B));
          expect(palette.thumbnailRadius, 12);
          expect(palette.navIndicator, const Color(0x33BAC3FF));
          expect(palette.fabBackground, const Color(0xFFBAC3FF));
          expect(palette.fabForeground, const Color(0xFF192A6B));
        }
      });

      test('component themes follow the design', () {
        expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
        expect(theme.snackBarTheme.backgroundColor, palette.snackbarBackground);
        expect(theme.snackBarTheme.actionTextColor, palette.snackbarAccent);
        final snackShape = theme.snackBarTheme.shape! as RoundedRectangleBorder;
        expect(snackShape.borderRadius, BorderRadius.circular(12));
        expect(theme.floatingActionButtonTheme.shape, isA<StadiumBorder>());
        expect(
          theme.floatingActionButtonTheme.backgroundColor,
          palette.fabBackground,
        );
        expect(theme.bottomSheetTheme.showDragHandle, isTrue);
        expect(theme.cardTheme.elevation, 0);
        expect(theme.cardTheme.color, palette.cardBackground);
        expect(
          (theme.cardTheme.shape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(16),
        );
        expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
      });

      test('body text pairs reach 4.5:1', () {
        Color over(Color top, Color bottom) => Color.alphaBlend(top, bottom);
        final card = palette.cardBackground;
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
          'onPrimaryFixed/primaryFixed': (
            scheme.onPrimaryFixed,
            scheme.primaryFixed,
          ),
          'onError/error': (scheme.onError, scheme.error),
          'onErrorContainer/errorContainer': (
            scheme.onErrorContainer,
            scheme.errorContainer,
          ),
          'onInverseSurface/inverseSurface': (
            scheme.onInverseSurface,
            scheme.inverseSurface,
          ),
          'error/surface': (scheme.error, scheme.surface),
          'primary/surface': (scheme.primary, scheme.surface),
          'title/card': (palette.titleText, card),
          'subtitle/card': (palette.subtitleText, card),
          'accentText/card': (palette.accentText, card),
          'meta/card': (palette.metaText, card),
          'brand/header': (
            palette.brandText,
            over(palette.headerBackground, scheme.surface),
          ),
          'badge fg/bg': (palette.badge.foreground, palette.badge.background),
          'sort pill fg/bg': (
            palette.sortPill.foreground,
            palette.sortPill.background,
          ),
          'filter selected fg/bg': (
            palette.filterSelected.foreground,
            palette.filterSelected.background,
          ),
          'filter unselected fg/bg': (
            palette.filterUnselected.foreground,
            palette.filterUnselected.background,
          ),
          'pending fg/bg': (
            palette.pendingChip.foreground,
            palette.pendingChip.background,
          ),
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
          'fab fg/bg': (palette.fabForeground, palette.fabBackground),
          'nav selected/bar': (
            palette.navSelected,
            over(palette.navBackground, scheme.surface),
          ),
          'nav unselected/bar': (
            palette.navUnselected,
            over(palette.navBackground, scheme.surface),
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
        final card = palette.cardBackground;
        final pairs = <String, (Color, Color)>{
          'subtleText (action icons)/card': (palette.subtleText, card),
          'metaIcon/card': (palette.metaIcon, card),
          'favorite/card': (palette.favorite, card),
          'outline/surface': (scheme.outline, scheme.surface),
          'header icon/surface': (palette.headerIcon, scheme.surface),
          'header more icon/surface': (palette.headerMoreIcon, scheme.surface),
          'avatar icon/bg': (
            palette.avatarForeground,
            palette.avatarBackground,
          ),
          'sort pill icon/bg': (
            palette.sortPill.iconColor,
            palette.sortPill.background,
          ),
          'filter check/selected': (
            palette.filterSelected.iconColor,
            palette.filterSelected.background,
          ),
          'snackbar icon/bg': (
            palette.snackbarIcon,
            palette.snackbarBackground,
          ),
          'play icon/circle': (
            palette.playIcon,
            Color.alphaBlend(palette.playCircle, const Color(0xFF000000)),
          ),
          for (final s in BookmarkSource.values) ...{
            'chip ${s.name} icon/bg': (
              palette.sourceChip(s).iconColor,
              palette.sourceChip(s).background,
            ),
            'filter ${s.name} icon/unselected': (
              palette.filterIcon(s),
              palette.filterUnselected.background,
            ),
          },
        };
        expect(_failing(pairs, _large), isEmpty);
      });
    });
  }
}
