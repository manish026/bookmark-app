import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  final h = Harness();

  Future<void> show(WidgetTester tester, Bookmark b) async {
    await tester.pumpWidget(
      h.app(
        Scaffold(
          body: BookmarkCard(bookmark: b, now: epoch, onTap: () {}),
        ),
      ),
    );
  }

  testWidgets('full card shows title, description, chip, date, image', (
    tester,
  ) async {
    await show(
      tester,
      makeBookmark(
        'a',
        title: 'Great post',
        description: 'About things',
        imageUrl: 'https://img/x.png',
        siteName: 'Example',
        createdAt: epoch.subtract(const Duration(hours: 3)),
      ),
    );
    expect(find.text('Great post'), findsOneWidget);
    expect(find.text('About things'), findsOneWidget);
    expect(find.text('Example'), findsOneWidget);
    expect(find.text('3h ago'), findsOneWidget);
    expect(find.byKey(const ValueKey('img:https://img/x.png')), findsOneWidget);
    expect(find.text('fetching details…'), findsNothing);
    final desc = tester.widget<Text>(find.text('About things'));
    expect(desc.maxLines, 2);
  });

  testWidgets('title falls back to host, then placeholder icon by source', (
    tester,
  ) async {
    await show(
      tester,
      makeBookmark(
        'a',
        url: 'https://www.youtube.com/watch?v=1',
        source: BookmarkSource.youtube,
      ),
    );
    expect(find.text('www.youtube.com'), findsOneWidget);
    expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
    // Chip falls back to the source label when no site name.
    expect(find.text('YouTube'), findsOneWidget);
  });

  testWidgets('pending metadata shows the fetching indicator', (tester) async {
    await show(tester, makeBookmark('a', status: MetadataStatus.pending));
    expect(find.text('fetching details…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('placeholder icon differs per source', (tester) async {
    final seen = <IconData>{};
    for (final s in BookmarkSource.values) {
      await show(tester, makeBookmark('a', source: s));
      final icon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(BookmarkImage),
          matching: find.byType(Icon),
        ),
      );
      seen.add(icon.icon!);
    }
    expect(seen.length, greaterThan(3));
  });

  testWidgets('tap invokes onTap and tap target is at least 48dp', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      h.app(
        Scaffold(
          body: BookmarkCard(
            bookmark: makeBookmark('a', title: 'T'),
            now: epoch,
            onTap: () => taps++,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(BookmarkCard));
    expect(taps, 1);
    expect(
      tester.getSize(find.byType(InkWell)).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('dark theme renders without error', (tester) async {
    await tester.pumpWidget(
      h.app(
        Scaffold(
          body: BookmarkCard(
            bookmark: makeBookmark('a', title: 'T', description: 'D'),
            now: epoch,
            onTap: () {},
          ),
        ),
        theme: ThemeData.dark(useMaterial3: true),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  test('relativeSavedDate buckets', () {
    String r(Duration d) => relativeSavedDate(epoch.subtract(d), epoch);
    expect(r(const Duration(seconds: 10)), 'Just now');
    expect(r(const Duration(minutes: 5)), '5m ago');
    expect(r(const Duration(hours: 2)), '2h ago');
    expect(r(const Duration(days: 3)), '3d ago');
    expect(r(const Duration(days: 30)), '15 Oct 2026');
  });
}
