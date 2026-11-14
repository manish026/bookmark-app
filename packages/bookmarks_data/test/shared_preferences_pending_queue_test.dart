import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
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

  group('two instances over one store (stale tabs)', () {
    Future<SharedPreferencesPendingQueue> tab() async {
      final q = SharedPreferencesPendingQueue(
        preferences: await SharedPreferences.getInstance(),
      );
      SharedPreferences.resetStatic();
      return q;
    }

    test('enqueue from a stale instance keeps the other tab entries', () async {
      final a = await tab();
      final b = await tab();
      await a.enqueue(_share('https://x.com', uid: 'u1'));
      await b.enqueue(_share('https://y.com', uid: 'u1'));
      final fresh = SharedPreferencesPendingQueue();
      expect((await fresh.entriesFor('u1')).map((e) => e.url), [
        'https://x.com',
        'https://y.com',
      ]);
    });

    test('remove in one tab is not resurrected by the other', () async {
      final a = await tab();
      final b = await tab();
      final x = _share('https://x.com', uid: 'u1');
      await a.enqueue(x);
      await b.remove(x);
      await a.enqueue(_share('https://z.com', uid: 'u1'));
      expect((await b.entriesFor('u1')).map((e) => e.url), ['https://z.com']);
    });

    test('concurrent calls on each instance stay serialised', () async {
      final a = await tab();
      final b = await tab();
      await Future.wait([
        for (var i = 0; i < 10; i++) a.enqueue(_share('https://a.com/$i')),
      ]);
      await Future.wait([
        for (var i = 0; i < 10; i++) b.enqueue(_share('https://b.com/$i')),
      ]);
      expect(await a.countFor('u1'), 20);
    });
  });

  group('drainNativeInbox', () {
    const channel = MethodChannel('dev.bookmarkinbox.app/inbox');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;

    Map<String, Object?> batch(List<Object?> items, [String token = 'tok-1']) =>
        {'token': token, 'items': items};

    void mockNative(Object? Function(MethodCall call) onCall) {
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return onCall(call);
      });
    }

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('no-op when the platform has no plugin', () async {
      final q = SharedPreferencesPendingQueue();
      await q.drainNativeInbox(uid: 'u1');
      expect(await q.countFor('u1'), 0);
    });

    test('enqueues items tagged with their own uid else the passed uid, '
        'skips malformed ones and still commits', () async {
      mockNative(
        (call) => call.method == 'drainBegin'
            ? batch([
                {
                  'url': 'https://a.com',
                  'queuedAt': 1700000000000,
                  'uid': 'u2',
                },
                {'url': 'https://b.com', 'queuedAt': 1700000001000},
                {'queuedAt': 5},
                'junk',
              ])
            : null,
      );
      final q = SharedPreferencesPendingQueue();
      await q.drainNativeInbox(uid: 'u1');
      expect(calls.map((c) => c.method), ['drainBegin', 'drainCommit']);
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
    });

    test('drainBegin takes no arguments', () async {
      mockNative((call) => batch([]));
      await SharedPreferencesPendingQueue().drainNativeInbox(uid: 'u1');
      expect(calls.first.method, 'drainBegin');
      expect(calls.first.arguments, isNull);
    });

    test(
      'commit carries the token and happens only after all enqueues',
      () async {
        var urlsAtCommit = <String>[];
        final q = SharedPreferencesPendingQueue();
        mockNative((call) async {
          if (call.method == 'drainBegin') {
            return batch([
              {'url': 'https://a.com', 'queuedAt': 1},
              {'url': 'https://b.com', 'queuedAt': 2},
            ], 'tok-42');
          }
          urlsAtCommit = [for (final e in await q.entriesFor('u1')) e.url];
          return null;
        });
        await q.drainNativeInbox(uid: 'u1');
        expect(calls.map((c) => c.method), ['drainBegin', 'drainCommit']);
        expect(calls.last.arguments, {'token': 'tok-42'});
        expect(urlsAtCommit, ['https://a.com', 'https://b.com']);
      },
    );

    test(
      'no commit when an enqueue throws; re-delivery does not duplicate',
      () async {
        final items = [
          {'url': 'https://a.com', 'queuedAt': 1},
          {'url': 'https://b.com', 'queuedAt': 2},
        ];
        mockNative((call) => call.method == 'drainBegin' ? batch(items) : null);
        final failing = SharedPreferencesPendingQueue(
          preferences: _FlakyPrefs(await SharedPreferences.getInstance()),
        );
        await failing.drainNativeInbox(uid: 'u1');
        expect(calls.map((c) => c.method), ['drainBegin']);
        expect(await failing.countFor('u1'), 1);

        calls.clear();
        final q = SharedPreferencesPendingQueue();
        await q.drainNativeInbox(uid: 'u1');
        expect(calls.map((c) => c.method), ['drainBegin', 'drainCommit']);
        expect((await q.entriesFor('u1')).map((e) => e.url), [
          'https://a.com',
          'https://b.com',
        ]);
      },
    );

    test('items without any uid are queued untagged', () async {
      mockNative(
        (call) => call.method == 'drainBegin'
            ? batch([
                {'url': 'https://a.com', 'queuedAt': 1},
              ])
            : null,
      );
      final q = SharedPreferencesPendingQueue();
      await q.drainNativeInbox();
      expect((await q.entriesFor('anyone')).single.uid, isNull);
    });

    test(
      'null or malformed begin results and platform errors are tolerated',
      () async {
        final q = SharedPreferencesPendingQueue();
        mockNative((call) => null);
        await q.drainNativeInbox(uid: 'u1');
        mockNative((call) => <String>['not a map']);
        await q.drainNativeInbox(uid: 'u1');
        mockNative((call) => {'token': 5, 'items': <Object?>[]});
        await q.drainNativeInbox(uid: 'u1');
        expect(calls.map((c) => c.method), ['drainBegin']);
        mockNative((call) => throw PlatformException(code: 'boom'));
        await q.drainNativeInbox(uid: 'u1');
        expect(await q.countFor('u1'), 0);
      },
    );

    test(
      'a failing commit keeps the items; re-delivery does not duplicate',
      () async {
        mockNative((call) {
          if (call.method == 'drainCommit') {
            throw PlatformException(code: 'commit-failed');
          }
          return batch([
            {'url': 'https://a.com', 'queuedAt': 1},
          ]);
        });
        final q = SharedPreferencesPendingQueue();
        await q.drainNativeInbox(uid: 'u1');
        await q.drainNativeInbox(uid: 'u1');
        expect(await q.countFor('u1'), 1);
      },
    );

    test('draining twice does not duplicate', () async {
      mockNative(
        (call) => call.method == 'drainBegin'
            ? batch([
                {'url': 'https://a.com', 'queuedAt': 1},
              ])
            : null,
      );
      final q = SharedPreferencesPendingQueue();
      await q.drainNativeInbox(uid: 'u1');
      await q.drainNativeInbox(uid: 'u1');
      expect(await q.countFor('u1'), 1);
    });
  });
}

/// Real prefs, but the second `setString` throws (a storage failure).
class _FlakyPrefs extends Mock implements SharedPreferences {
  _FlakyPrefs(this._real);
  final SharedPreferences _real;
  int _writes = 0;

  @override
  Future<void> reload() => _real.reload();

  @override
  String? getString(String key) => _real.getString(key);

  @override
  Future<bool> setString(String key, String value) {
    if (++_writes == 2) throw StateError('disk full');
    return _real.setString(key, value);
  }
}
