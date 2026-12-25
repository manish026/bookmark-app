import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  late Harness h;
  late FakeLinkSummarizer summarizer;
  setUp(() {
    h = Harness();
    summarizer = FakeLinkSummarizer()
      ..fallback = const Result.ok(
        LinkSummary(en: 'Short.', hi: 'छोटा।', tags: ['ai']),
      );
  });

  Future<void> show(
    WidgetTester tester,
    Bookmark b, {
    bool enabled = true,
  }) async {
    await h.repo.upsert(b);
    await tester.pumpWidget(
      h.app(
        const BookmarkListScreen(),
        summarizer: enabled ? summarizer : null,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('nothing is summarised until the button is tapped', (
    tester,
  ) async {
    await show(tester, makeBookmark('a', title: 'T'));
    expect(summarizer.calls, isEmpty);
    await tap(tester, 'Summarise');
    expect(summarizer.calls, hasLength(1));
    expect(find.text('Short.'), findsOneWidget);
    expect(h.opener.opened, isEmpty);
    expect(h.repo.snapshot.single.summary, 'Short.');
    expect(h.repo.snapshot.single.tags, ['ai']);
  });

  testWidgets('a stored summary opens without a new request', (tester) async {
    await show(tester, makeBookmark('a', title: 'T').copyWith(summary: 'Old.'));
    expect(find.text('Old.'), findsNothing);
    await tap(tester, 'Summary');
    expect(find.text('Old.'), findsOneWidget);
    expect(find.text('हिन्दी'), findsNothing);
    expect(summarizer.calls, isEmpty);
  });

  testWidgets('shows the points under the main message', (tester) async {
    await show(
      tester,
      makeBookmark('a', title: 'T').copyWith(
        summary: 'Go in winter.\n• Buses run half-hourly.\n• Huts close.',
      ),
    );
    await tap(tester, 'Summary');
    expect(find.text('Go in winter.'), findsOneWidget);
    expect(find.text('Buses run half-hourly.'), findsOneWidget);
    expect(find.text('Huts close.'), findsOneWidget);
  });

  testWidgets('switches between English and Hindi', (tester) async {
    await show(tester, makeBookmark('a', title: 'T'));
    await tap(tester, 'Summarise');
    await tap(tester, 'हिन्दी');
    expect(find.text('छोटा।'), findsOneWidget);
    await tap(tester, 'English');
    expect(find.text('Short.'), findsOneWidget);
  });

  testWidgets('a failure can be tried again', (tester) async {
    const ok = Result.ok(LinkSummary(en: 'Short.', tags: []));
    summarizer.fallback = const Result.err(Offline());
    await show(tester, makeBookmark('a', title: 'T'));
    await tap(tester, 'Summarise');
    expect(find.textContaining('Check your connection'), findsOneWidget);
    summarizer.fallback = ok;
    await tap(tester, 'Try again');
    expect(find.text('Short.'), findsOneWidget);
  });

  testWidgets('a video says what was summarised, or why not', (tester) async {
    summarizer.fallback = const Result.err(InvalidInput());
    await show(
      tester,
      makeBookmark('a', title: 'T', source: BookmarkSource.youtube),
    );
    await tap(tester, 'Summarise');
    expect(find.text('Summary of the description'), findsOneWidget);
    expect(find.textContaining('no description'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('no button without a service or before details load', (
    tester,
  ) async {
    await show(tester, makeBookmark('a', title: 'T'), enabled: false);
    expect(find.text('Summarise'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    h = Harness();
    await show(tester, makeBookmark('b', status: MetadataStatus.pending));
    expect(find.text('Summarise'), findsNothing);
  });
}
