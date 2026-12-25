import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  group('card summary', () {
    Future<void> show(WidgetTester tester, Bookmark b, {VoidCallback? onTap}) =>
        tester.pumpWidget(
          Harness().app(
            Scaffold(
              body: BookmarkCard(
                bookmark: b,
                now: epoch,
                onTap: onTap ?? () {},
              ),
            ),
          ),
        );

    testWidgets('switches between English and Hindi without opening', (
      tester,
    ) async {
      var opened = 0;
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'T',
        ).copyWith(summary: 'Short.', summaryHi: 'छोटा।'),
        onTap: () => opened++,
      );
      expect(find.text('Short.'), findsOneWidget);
      await tester.tap(find.text('हिन्दी'));
      await tester.pump();
      expect(find.text('छोटा।'), findsOneWidget);
      expect(find.text('Short.'), findsNothing);
      await tester.tap(find.text('English'));
      await tester.pump();
      expect(find.text('Short.'), findsOneWidget);
      expect(opened, 0);
    });

    testWidgets('says when a video summary is of its description', (
      tester,
    ) async {
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'T',
          source: BookmarkSource.youtube,
        ).copyWith(summary: 'S.'),
      );
      expect(find.text('Summary of the description'), findsOneWidget);
    });

    testWidgets('no switch without Hindi, nothing without a summary', (
      tester,
    ) async {
      await show(tester, makeBookmark('a', title: 'T').copyWith(summary: 'S.'));
      expect(find.text('S.'), findsOneWidget);
      expect(find.text('हिन्दी'), findsNothing);
      await show(tester, makeBookmark('b', title: 'T'));
      expect(find.text('Summary'), findsNothing);
    });
  });

  group('SummaryRunner', () {
    late Harness h;
    late FakeLinkSummarizer summarizer;
    setUp(() {
      h = Harness();
      summarizer = FakeLinkSummarizer()
        ..fallback = const Result.ok(LinkSummary(en: 'S.', tags: ['ai']));
    });

    Future<void> mount(WidgetTester tester, {bool enabled = true}) =>
        tester.pumpWidget(
          h.app(
            const SummaryRunner(child: Text('child')),
            summarizer: enabled ? summarizer : null,
          ),
        );
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 600));
      }
    }

    testWidgets('summarises a link once its details are loaded', (
      tester,
    ) async {
      await mount(tester);
      await h.repo.upsert(makeBookmark('a', status: MetadataStatus.pending));
      await settle(tester);
      expect(summarizer.calls, isEmpty);
      await h.repo.applyMetadata(
        id: 'a',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 1,
        ),
      );
      await settle(tester);
      expect(h.repo.snapshot.single.summary, 'S.');
      expect(summarizer.calls, hasLength(1));
    });

    testWidgets('a failure is tried once per resume, up to the limit', (
      tester,
    ) async {
      summarizer.fallback = const Result.err(Unknown());
      await h.repo.upsert(makeBookmark('a'));
      await mount(tester);
      await settle(tester);
      await h.repo.setFavorite('a', true);
      await settle(tester);
      expect(summarizer.calls, hasLength(1));
      for (var i = 0; i < 4; i++) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settle(tester);
      }
      expect(summarizer.calls, hasLength(SummarizeBookmarks.maxAttempts));
    });

    testWidgets('offline: waits, then retries when the app resumes', (
      tester,
    ) async {
      summarizer.fallback = const Result.err(Offline());
      await h.repo.upsert(makeBookmark('a'));
      await mount(tester);
      await settle(tester);
      expect(summarizer.calls, hasLength(1));
      summarizer.fallback = const Result.ok(LinkSummary(en: 'S.', tags: []));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(h.repo.snapshot.single.summary, 'S.');
    });

    testWidgets('does nothing without a summarizer', (tester) async {
      await h.repo.upsert(makeBookmark('a'));
      await mount(tester, enabled: false);
      await settle(tester);
      expect(h.repo.snapshot.single.summary, isNull);
      expect(find.text('child'), findsOneWidget);
    });
  });
}
