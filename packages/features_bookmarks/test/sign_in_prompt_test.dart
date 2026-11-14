import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const _title = 'Keep your links safe and on all your devices';
const _body =
    'Sign in with Google to sync your bookmarks. '
    'You can keep using the app without an account.';
const _screen = BookmarkListScreen();

Future<void> _settle(WidgetTester tester) async {
  // Pending cards animate forever, so pumpAndSettle would time out.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _seed(Harness h, int n, {MetadataStatus? newest}) async {
  for (var i = 0; i < n; i++) {
    await h.repo.upsert(
      makeBookmark(
        'b$i',
        title: i == n - 1 && newest == MetadataStatus.pending
            ? null
            : 'Item $i',
        createdAt: epoch.add(Duration(minutes: i)),
        status: i == n - 1 && newest != null ? newest : MetadataStatus.complete,
      ),
    );
  }
}

void testNarrow(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await body(tester);
    });

void _wide(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('when it appears', () {
    testNarrow('first save: only after the card finished enriching', (
      tester,
    ) async {
      final h = Harness(signedIn: false);
      await _seed(h, 1, newest: MetadataStatus.pending);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsNothing);
      expect(h.promptStore.state.promptsShown, 0);

      await h.repo.applyMetadata(
        id: 'b0',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 1,
          title: 'Fetched title',
        ),
      );
      await _settle(tester);
      expect(find.text('Fetched title'), findsOneWidget);
      expect(find.text(_title), findsOneWidget);
      expect(find.text(_body), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Continue with Google'),
        findsOneWidget,
      );
      expect(find.text('Not now'), findsOneWidget);
      expect(find.text("Don't ask again"), findsNothing);
      expect(h.promptStore.state.promptsShown, 1);
    });

    testNarrow('failed enrichment still counts as finished', (tester) async {
      final h = Harness(signedIn: false);
      await _seed(h, 1, newest: MetadataStatus.failed);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsOneWidget);
    });

    testNarrow('enrichment disabled (web): no waiting for details', (
      tester,
    ) async {
      final h = Harness(signedIn: false, enrichmentEnabled: false);
      await _seed(h, 1, newest: MetadataStatus.pending);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsOneWidget);
    });

    testNarrow('never while signed in', (tester) async {
      final h = Harness();
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsNothing);
      expect(h.promptStore.state.promptsShown, 0);
    });

    testNarrow('not with an empty list', (tester) async {
      final h = Harness(signedIn: false);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsNothing);
    });

    testNarrow('not shown twice in one session', (tester) async {
      var clock = epoch;
      final h = Harness(signedIn: false, now: () => clock);
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      await tester.tap(find.text('Not now'));
      await _settle(tester);
      expect(find.text(_title), findsNothing);

      // The policy would allow the next prompt (3 saves, 8 days later) but
      // this session already showed one.
      clock = epoch.add(const Duration(days: 8));
      await h.repo.upsert(makeBookmark('x', title: 'X', createdAt: epoch));
      await h.repo.upsert(makeBookmark('y', title: 'Y', createdAt: epoch));
      await _settle(tester);
      expect(find.text(_title), findsNothing);
      expect(h.promptStore.state.promptsShown, 1);
      expect(h.promptStore.state.saveCount, 3);
    });
  });

  group('thresholds (real policy, injected clock)', () {
    testNarrow('second prompt waits for 3 saves', (tester) async {
      final h = Harness(
        signedIn: false,
        now: () => epoch.add(const Duration(days: 8)),
        promptState: SignInPromptState(promptsShown: 1, lastPromptAt: epoch),
      );
      await _seed(h, 2);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsNothing);
      await h.repo.upsert(makeBookmark('c', title: 'C', createdAt: epoch));
      await _settle(tester);
      expect(find.text(_title), findsOneWidget);
    });

    testNarrow('not within 7 days of the last prompt', (tester) async {
      final h = Harness(
        signedIn: false,
        now: () => epoch.add(const Duration(days: 3)),
        promptState: SignInPromptState(promptsShown: 1, lastPromptAt: epoch),
      );
      await _seed(h, 3);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsNothing);
    });

    testNarrow('dismissed forever is respected', (tester) async {
      final h = Harness(
        signedIn: false,
        promptState: const SignInPromptState(dismissedForever: true),
      );
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsNothing);
    });

    testNarrow('the 3rd prompt offers Dont ask again, which persists', (
      tester,
    ) async {
      final h = Harness(
        signedIn: false,
        now: () => epoch.add(const Duration(days: 30)),
        promptState: SignInPromptState(promptsShown: 2, lastPromptAt: epoch),
      );
      await _seed(h, 10);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsOneWidget);
      expect(h.promptStore.state.promptsShown, 3);
      await tester.tap(find.text("Don't ask again"));
      await _settle(tester);
      expect(find.text(_title), findsNothing);
      expect(h.promptStore.state.dismissedForever, isTrue);
    });
  });

  group('actions', () {
    testNarrow('Not now closes, persists the show, keeps the list', (
      tester,
    ) async {
      final h = Harness(signedIn: false);
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      await tester.tap(find.text('Not now'));
      await _settle(tester);
      expect(find.text(_title), findsNothing);
      expect(find.text('Item 0'), findsOneWidget);
      expect(h.promptStore.state.promptsShown, 1);
      expect(h.promptStore.state.lastPromptAt, epoch);
      expect(h.promptStore.state.dismissedForever, isFalse);
      expect(h.signInRequests, 0);
    });

    testNarrow('swiping the sheet away counts as Not now', (tester) async {
      final h = Harness(signedIn: false);
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      expect(find.text(_title), findsNothing);
      expect(h.promptStore.state.promptsShown, 1);
    });

    testNarrow('Continue with Google requests sign-in', (tester) async {
      final h = Harness(signedIn: false);
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      await tester.tap(find.text('Continue with Google'));
      await _settle(tester);
      expect(h.signInRequests, 1);
      expect(find.text(_title), findsNothing);
    });

    testNarrow('is accessible: header semantics and 48dp targets', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final h = Harness(signedIn: false);
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(
        tester.getSemantics(find.text(_title)),
        matchesSemantics(
          label: _title,
          isHeader: true,
          textDirection: TextDirection.ltr,
        ),
      );
      for (final button in [
        find.widgetWithText(FilledButton, 'Continue with Google'),
        find.widgetWithText(TextButton, 'Not now'),
      ]) {
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      }
      handle.dispose();
    });
  });

  group('layout', () {
    testNarrow('narrow: bottom sheet, no banner', (tester) async {
      final h = Harness(signedIn: false);
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      expect(find.text(_title), findsOneWidget);
      expect(find.byKey(const ValueKey('sign-in-banner')), findsNothing);
    });

    testWidgets('wide: inline banner above the list, no sheet', (tester) async {
      _wide(tester);
      final h = Harness(signedIn: false);
      await _seed(h, 1);
      await h.pump(tester, _screen);
      await _settle(tester);
      final banner = find.byKey(const ValueKey('sign-in-banner'));
      expect(banner, findsOneWidget);
      expect(
        tester.getBottomLeft(banner).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(BookmarkCard)).dy),
      );
      // The list stays usable while the banner is up.
      await tester.tap(find.text('Item 0'));
      await tester.pump();
      expect(h.opener.opened, hasLength(1));
      await tester.tap(find.text('Not now'));
      await _settle(tester);
      expect(find.byKey(const ValueKey('sign-in-banner')), findsNothing);
      expect(h.promptStore.state.promptsShown, 1);
    });
  });
}
