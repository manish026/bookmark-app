import 'package:bookmark_app/theme/app_theme.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('BookmarkPalette', () {
    test('every source has a chip style in light and dark', () {
      for (final palette in [BookmarkPalette.light, BookmarkPalette.dark]) {
        for (final source in BookmarkSource.values) {
          expect(palette.filterIcon(source).a, 1, reason: '$source filter');
          final chip = palette.sourceChip(source);
          expect(chip.background.a, 1, reason: '$source background');
          expect(chip.foreground.a, 1, reason: '$source foreground');
          expect(chip.border.a, 1, reason: '$source border');
          expect(chip.iconColor.a, 1, reason: '$source icon');
        }
      }
    });

    test('copyWith replaces only the given fields', () {
      const red = Color(0xFFFF0000);
      final copy = BookmarkPalette.light.copyWith(cardBorder: red);
      expect(copy.cardBorder, red);
      expect(copy.hairline, BookmarkPalette.light.hairline);
      expect(copy.chips, BookmarkPalette.light.chips);
    });

    test('lerp hits both ends and blends the middle', () {
      const a = BookmarkPalette.light;
      const b = BookmarkPalette.dark;
      expect(a.lerp(b, 0).cardBorder, a.cardBorder);
      expect(a.lerp(b, 1).cardBorder, b.cardBorder);
      expect(
        a.lerp(b, 0.5).cardBorder,
        Color.lerp(a.cardBorder, b.cardBorder, 0.5),
      );
      expect(
        a.lerp(b, 1).sourceChip(BookmarkSource.x),
        b.sourceChip(BookmarkSource.x),
      );
      expect(a.lerp(null, 0.5), a);
    });

    testWidgets('of() uses the registered extension', (tester) async {
      late BookmarkPalette seen;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (c) {
              seen = BookmarkPalette.of(c);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(seen, BookmarkPalette.light);
    });

    testWidgets('of() falls back by brightness without the extension', (
      tester,
    ) async {
      late BookmarkPalette seen;
      Widget host(Brightness b) => MaterialApp(
        theme: ThemeData(brightness: b),
        home: Builder(
          builder: (c) {
            seen = BookmarkPalette.of(c);
            return const SizedBox();
          },
        ),
      );
      await tester.pumpWidget(host(Brightness.light));
      expect(seen, BookmarkPalette.light);
      await tester.pumpWidget(host(Brightness.dark));
      await tester.pumpAndSettle();
      expect(seen, BookmarkPalette.dark);
    });
  });
}
