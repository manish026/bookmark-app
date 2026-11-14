import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PendingShare _share(
  String url, {
  String? uid,
  SavedFrom from = SavedFrom.share,
  int ms = 1000,
}) => PendingShare(
  url: url,
  savedFrom: from,
  queuedAt: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
  uid: uid,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('queue', () {
    test('enqueue then entriesFor returns the entry', () async {
      final q = SharedPreferencesPendingQueue();
      final s = _share('https://a.com', uid: 'u1', from: SavedFrom.add);
      await q.enqueue(s);
      expect(await q.entriesFor('u1'), [s]);
    });

    test('entriesFor returns tagged-to-uid plus untagged only', () async {
      final q = SharedPreferencesPendingQueue();
      final mine = _share('https://mine.com', uid: 'u1');
      final theirs = _share('https://theirs.com', uid: 'u2');
      final loose = _share('https://loose.com');
      await q.enqueue(mine);
      await q.enqueue(theirs);
      await q.enqueue(loose);
      expect(await q.entriesFor('u1'), [mine, loose]);
      expect(await q.entriesFor('u2'), [theirs, loose]);
      expect(await q.entriesFor('u3'), [loose]);
    });

    test('countFor counts tagged-to-uid plus untagged', () async {
      final q = SharedPreferencesPendingQueue();
      await q.enqueue(_share('https://a.com', uid: 'u1'));
      await q.enqueue(_share('https://b.com', uid: 'u2'));
      await q.enqueue(_share('https://c.com'));
      expect(await q.countFor('u1'), 2);
      expect(await q.countFor('u2'), 2);
      expect(await q.countFor('u9'), 1);
    });

    test('enqueue dedupes identical url+uid', () async {
      final q = SharedPreferencesPendingQueue();
      await q.enqueue(_share('https://a.com', uid: 'u1', ms: 1));
      await q.enqueue(_share('https://a.com', uid: 'u1', ms: 2));
      await q.enqueue(_share('https://a.com', uid: 'u2', ms: 3));
      await q.enqueue(_share('https://a.com', ms: 4));
      expect(await q.entriesFor('u1'), hasLength(2));
      expect(await q.countFor('u2'), 2);
      expect(await q.countFor('u3'), 1);
      expect(
        (await q.entriesFor('u1')).first.queuedAt.millisecondsSinceEpoch,
        1,
      );
    });

    test('remove deletes only the matching entry', () async {
      final q = SharedPreferencesPendingQueue();
      final a = _share('https://a.com', uid: 'u1');
      final b = _share('https://b.com', uid: 'u1');
      await q.enqueue(a);
      await q.enqueue(b);
      await q.remove(a);
      expect(await q.entriesFor('u1'), [b]);
      await q.remove(a);
      expect(await q.entriesFor('u1'), [b]);
    });

    test('persists across instances', () async {
      final s = _share('https://a.com', uid: 'u1');
      await SharedPreferencesPendingQueue().enqueue(s);
      expect(await SharedPreferencesPendingQueue().entriesFor('u1'), [s]);
    });

    test('concurrent enqueues are not lost', () async {
      final q = SharedPreferencesPendingQueue();
      await Future.wait([
        for (var i = 0; i < 20; i++) q.enqueue(_share('https://x.com/$i')),
      ]);
      expect(await q.countFor('u1'), 20);
    });

    test('corrupt stored data yields an empty queue', () async {
      SharedPreferences.setMockInitialValues({
        SharedPreferencesPendingQueue.storageKey: 'not json',
      });
      final q = SharedPreferencesPendingQueue();
      expect(await q.entriesFor('u1'), isEmpty);
      final s = _share('https://a.com');
      await q.enqueue(s);
      expect(await q.entriesFor('u1'), [s]);
    });

    test('malformed entries are skipped', () async {
      SharedPreferences.setMockInitialValues({
        SharedPreferencesPendingQueue.storageKey:
            '[{"url":"https://ok.com","savedFrom":"share","queuedAt":5},'
            '{"nourl":1},"junk",{"url":"https://odd.com","savedFrom":"zzz","queuedAt":"x"}]',
      });
      final entries = await SharedPreferencesPendingQueue().entriesFor('u1');
      expect(entries.map((e) => e.url), ['https://ok.com', 'https://odd.com']);
      expect(entries.last.savedFrom, SavedFrom.share);
    });
  });

  group('drainNativeInbox', () {
    const channel = MethodChannel('dev.bookmarkinbox.app/inbox');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('no-op when the platform has no plugin', () async {
      final q = SharedPreferencesPendingQueue();
      await q.drainNativeInbox(uid: 'u1');
      expect(await q.countFor('u1'), 0);
    });

    test(
      'enqueues items tagged with their own uid else the passed uid',
      () async {
        MethodCall? seen;
        messenger.setMockMethodCallHandler(channel, (call) async {
          seen = call;
          return <Object?>[
            {'url': 'https://a.com', 'queuedAt': 1700000000000, 'uid': 'u2'},
            {'url': 'https://b.com', 'queuedAt': 1700000001000},
            {'queuedAt': 5},
            'junk',
          ];
        });
        final q = SharedPreferencesPendingQueue();
        await q.drainNativeInbox(uid: 'u1');
        expect(seen?.method, 'drain');
        final u1 = await q.entriesFor('u1');
        expect(u1.map((e) => e.url), ['https://b.com']);
        expect(u1.single.uid, 'u1');
        expect(u1.single.savedFrom, SavedFrom.share);
        expect(
          u1.single.queuedAt,
          DateTime.fromMillisecondsSinceEpoch(1700000001000, isUtc: true),
        );
        final u2 = await q.entriesFor('u2');
        expect(u2.single.url, 'https://a.com');
        expect(u2.single.uid, 'u2');
      },
    );

    test('items without any uid are queued untagged', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => <Object?>[
          {'url': 'https://a.com', 'queuedAt': 1},
        ],
      );
      final q = SharedPreferencesPendingQueue();
      await q.drainNativeInbox();
      expect((await q.entriesFor('anyone')).single.uid, isNull);
    });

    test('a null result and platform errors are tolerated', () async {
      final q = SharedPreferencesPendingQueue();
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      await q.drainNativeInbox(uid: 'u1');
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'boom'),
      );
      await q.drainNativeInbox(uid: 'u1');
      expect(await q.countFor('u1'), 0);
    });

    test('draining twice does not duplicate', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => <Object?>[
          {'url': 'https://a.com', 'queuedAt': 1},
        ],
      );
      final q = SharedPreferencesPendingQueue();
      await q.drainNativeInbox(uid: 'u1');
      await q.drainNativeInbox(uid: 'u1');
      expect(await q.countFor('u1'), 1);
    });
  });
}
