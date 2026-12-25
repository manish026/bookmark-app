import 'package:bookmark_app/bootstrap.dart';
import 'package:bookmark_app/digest/digest_host.dart';
import 'package:bookmark_app/digest/digest_job.dart';
import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/digest/digest_store.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Platform implements DigestPlatform {
  bool allowed = true;
  int asked = 0;
  final scheduled = <String, DateTime>{};
  final shown = <(String, List<String>)>[];
  final planned = <(String, List<String>)>[];
  @override
  final opened = ValueNotifier(false);
  @override
  Future<void> start() async {}
  @override
  Future<bool> allowNotifications() async {
    asked++;
    return allowed;
  }

  @override
  Future<void> schedule(
    String day,
    DateTime due, {
    required String title,
    required List<String> lines,
  }) async {
    scheduled[day] = due;
    planned.add((title, lines));
  }

  @override
  Future<void> cancel(String day) async => scheduled.remove(day);
  @override
  Future<void> show({
    required String title,
    required List<String> lines,
  }) async => shown.add((title, lines));
}

class _Writer implements DigestWriter {
  _Writer(this.reply);
  final Result<List<DigestTopic>> Function(List<DigestLink>) reply;
  int calls = 0;
  @override
  Future<Result<List<DigestTopic>>> write(List<DigestLink> links) async {
    calls++;
    return reply(links);
  }
}

const _link = DigestLink(url: 'https://a.com/', title: 'Agents', tags: ['ai']);
const _store = DigestStore();
const _day = '2026-12-25';

void main() {
  late _Platform platform;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    platform = _Platform();
  });

  group('runDigestJob', () {
    Future<void> plan({bool hindi = false}) =>
        _store.savePlan(_day, (owner: 'u', hindi: hindi, links: [_link]));
    final writer = _Writer(
      (links) => Result.ok([
        DigestTopic(name: 'AI', en: 'Agents.', hi: 'एजेंट।', links: links),
      ]),
    );

    test('shows the topics, asks once, and keeps the digest', () async {
      await plan();
      for (var i = 0; i < 2; i++) {
        await runDigestJob(
          _day,
          store: _store,
          platform: platform,
          writer: writer,
        );
      }
      expect(writer.calls, 1);
      expect(platform.shown.single.$1, 'Today: AI');
      expect(platform.shown.single.$2, ['AI (1): Agents.']);
      expect((await _store.last())!.owner, 'u');
    });

    test('in Hindi', () async {
      await plan(hindi: true);
      await runDigestJob(
        _day,
        store: _store,
        platform: platform,
        writer: writer,
      );
      expect(platform.shown.single.$1, 'आज: AI');
      expect(platform.shown.single.$2.single, contains('एजेंट।'));
    });

    test('groups by tags when the service fails', () async {
      await plan();
      await runDigestJob(
        _day,
        store: _store,
        platform: platform,
        writer: _Writer((_) => const Result.err(Offline())),
      );
      expect(platform.shown.single.$2, ['ai (1): Agents']);
    });

    test('without a plan nothing is asked or shown', () async {
      final w = _Writer((_) => const Result.err(Offline()));
      await runDigestJob(_day, store: _store, platform: platform, writer: w);
      expect(w.calls, 0);
      expect(platform.shown, isEmpty);
    });
  });

  group('DigestHost', () {
    late InMemoryBookmarkRepository repo;
    final now = DateTime(2026, 12, 25, 12);
    setUp(() => repo = InMemoryBookmarkRepository(now: () => now));

    Future<void> save(String id, DateTime at) => repo.upsert(
      Bookmark(
        id: id,
        url: 'https://a.com/$id',
        normalizedUrl: 'https://a.com/$id',
        source: BookmarkSource.web,
        title: id,
        metadataStatus: MetadataStatus.complete,
        status: BookmarkStatus.unread,
        createdAt: at,
        updatedAt: at,
        savedFrom: SavedFrom.share,
      ),
    );

    Future<void> pump(WidgetTester tester, {DigestWriter? writer}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookmarkRepositoryProvider.overrideWithValue(repo),
            currentUidProvider.overrideWithValue('u'),
          ],
          child: MaterialApp(
            home: DigestHost(
              platform: platform,
              writer: writer,
              time: (hour: 20, minute: 0),
              now: () => now,
              child: const Text('home'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    }

    testWidgets("plans today's links for 20:00", (tester) async {
      await save('new', DateTime(2026, 12, 25, 11));
      await save('old', DateTime(2026, 12, 20));
      await pump(tester);
      expect(platform.scheduled, {_day: DateTime(2026, 12, 25, 20)});
      final plan = (await _store.plan(_day))!;
      expect([for (final l in plan.links) l.title], ['new']);
      expect(platform.planned.last.$1, '1 link saved today');
      expect(platform.planned.last.$2.last, '• new');
      await repo.delete('new');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(platform.scheduled, isEmpty);
      expect(await _store.plan(_day), isNull);
    });

    testWidgets('no new links: no question and no job', (tester) async {
      await save('old', DateTime(2026, 12, 20));
      await pump(tester);
      expect(platform.asked, 0);
      expect(platform.scheduled, isEmpty);
    });

    testWidgets('no permission: no job, asked once', (tester) async {
      platform.allowed = false;
      await save('a', DateTime(2026, 12, 25, 11));
      await pump(tester);
      await save('b', DateTime(2026, 12, 25, 11));
      await tester.pump(const Duration(seconds: 2));
      expect(platform.asked, 1);
      expect(platform.scheduled, isEmpty);
    });

    testWidgets('a tap makes the digest the job could not', (tester) async {
      const day = '2026-12-24';
      await _store.savePlan(day, (owner: 'u', hindi: false, links: [_link]));
      await save('new', DateTime(2026, 12, 25, 11));
      final writer = _Writer(
        (links) =>
            Result.ok([DigestTopic(name: 'AI', en: 'Agents.', links: links)]),
      );
      platform.opened.value = true;
      await pump(tester, writer: writer);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('AI (1)'), findsOneWidget);
      expect(writer.calls, 1);
      expect(await _store.plan(day), isNull);
    });

    testWidgets('planning keeps the plan a notification still needs', (
      tester,
    ) async {
      for (final day in ['2026-12-23', '2026-12-24']) {
        await _store.savePlan(day, (owner: 'u', hindi: false, links: [_link]));
      }
      await save('new', DateTime(2026, 12, 25, 11));
      await pump(tester);
      expect(await _store.plan('2026-12-24'), isNotNull);
      expect(await _store.plan('2026-12-23'), isNull);
    });

    for (final (owner, seen) in [('u', findsOneWidget), ('v', findsNothing)]) {
      testWidgets('a tap opens the digest of $owner', (tester) async {
        await _store.saveLast((
          owner: owner,
          hindi: false,
          topics: const [
            DigestTopic(name: 'AI', en: 'Agents.', links: [_link]),
          ],
        ));
        platform.opened.value = true;
        await pump(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('AI (1)'), seen);
        expect(find.text('Agents.'), seen);
        expect(platform.opened.value, isFalse);
      });
    }
  });

  test('the job gives way to the alarm after the grace time', () {
    final due = DateTime(2026, 12, 25, 20);
    expect(digestIsLate(due, DateTime(2026, 12, 25, 20, 2, 59)), isFalse);
    expect(digestIsLate(due, DateTime(2026, 12, 25, 20, 3)), isTrue);
  });

  test('parseDigestTime falls back to 20:00', () {
    expect(parseDigestTime('09:05'), (hour: 9, minute: 5));
    for (final bad in ['', '24:00', '9:7', 'x']) {
      expect(parseDigestTime(bad), (hour: 20, minute: 0));
    }
  });
}
