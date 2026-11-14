// Mocks of sealed Firestore types are the supported way to stub them.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:core/core.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _MockSnap extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class _MockQuerySnap extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _MockQueryDoc extends Mock
    implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _MockMetadata extends Mock implements SnapshotMetadata {}

Bookmark _bm(
  String id, {
  required DateTime createdAt,
  String? title,
  MetadataStatus status = MetadataStatus.pending,
  int attempts = 0,
}) => Bookmark(
  id: id,
  url: 'https://example.com/$id',
  normalizedUrl: 'https://example.com/$id',
  source: BookmarkSource.web,
  title: title,
  metadataStatus: status,
  metadataAttempts: attempts,
  status: BookmarkStatus.unread,
  createdAt: createdAt,
  updatedAt: createdAt,
  savedFrom: SavedFrom.add,
);

void main() {
  final t0 = DateTime.utc(2026, 11, 14, 10);
  late FakeFirebaseFirestore fake;
  late DateTime clock;
  late FirestoreBookmarkRepository repo;

  setUp(() {
    fake = FakeFirebaseFirestore();
    clock = DateTime.utc(2026, 11, 14, 12);
    repo = FirestoreBookmarkRepository(fake, 'u1', now: () => clock);
  });

  setUpAll(() {
    registerFallbackValue(const GetOptions());
    registerFallbackValue(<String, Object?>{});
    registerFallbackValue(SetOptions(merge: true));
  });

  test(
    'upsert creates the document under users/{uid}/bookmarks/{id}',
    () async {
      final b = _bm('a', createdAt: t0);
      final r = await repo.upsert(b);
      expect(r.valueOrNull, b);
      final doc = await fake.doc('users/u1/bookmarks/a').get();
      expect(doc.exists, isTrue);
      expect(doc.data()!['url'], 'https://example.com/a');
    },
  );

  test('upsert on existing id keeps createdAt and filled fields', () async {
    await repo.upsert(_bm('a', createdAt: t0, title: 'Filled'));
    clock = DateTime.utc(2026, 11, 15);
    final r = await repo.upsert(_bm('a', createdAt: clock, title: 'New'));
    final stored = r.valueOrNull!;
    expect(stored.createdAt, t0);
    expect(stored.title, 'Filled');
    expect(stored.updatedAt, clock);
    final page = (await repo.fetchPage()).valueOrNull!;
    expect(page.items, hasLength(1));
    expect(page.items.single.createdAt, t0);
    expect(page.items.single.updatedAt, clock);
  });

  test('watchBookmarks emits newest first and respects the limit', () async {
    await repo.upsert(_bm('old', createdAt: t0));
    await repo.upsert(_bm('mid', createdAt: t0.add(const Duration(hours: 1))));
    await repo.upsert(_bm('new', createdAt: t0.add(const Duration(hours: 2))));
    final first = await repo.watchBookmarks(limit: 2).first;
    expect(first.map((b) => b.id), ['new', 'mid']);
  });

  test('watchBookmarks reflects later writes immediately', () async {
    final emissions = <List<String>>[];
    final sub = repo.watchBookmarks().listen(
      (l) => emissions.add([for (final b in l) b.id]),
    );
    await Future<void>.delayed(Duration.zero);
    await repo.upsert(_bm('a', createdAt: t0));
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(emissions.last, ['a']);
  });

  test('fetchPage pages with a cursor until exhausted', () async {
    for (var i = 0; i < 5; i++) {
      await repo.upsert(_bm('b$i', createdAt: t0.add(Duration(hours: i))));
    }
    final p1 = (await repo.fetchPage(limit: 2)).valueOrNull!;
    expect(p1.items.map((b) => b.id), ['b4', 'b3']);
    expect(p1.nextCursor, isNotNull);
    final p2 = (await repo.fetchPage(
      cursor: p1.nextCursor,
      limit: 2,
    )).valueOrNull!;
    expect(p2.items.map((b) => b.id), ['b2', 'b1']);
    final p3 = (await repo.fetchPage(
      cursor: p2.nextCursor,
      limit: 2,
    )).valueOrNull!;
    expect(p3.items.map((b) => b.id), ['b0']);
    expect(p3.nextCursor, isNull);
  });

  test('fetchPage rejects a foreign cursor with Unknown', () async {
    final r = await repo.fetchPage(cursor: 'nope');
    expect(r.failureOrNull, isA<Unknown>());
  });

  test(
    'applyMetadata fills only null fields and sets status/attempts',
    () async {
      await repo.upsert(_bm('a', createdAt: t0, title: 'Keep'));
      final r = await repo.applyMetadata(
        id: 'a',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 1,
          title: 'Overwrite?',
          description: 'Desc',
          imageUrl: 'https://img',
          siteName: 'Site',
        ),
      );
      expect(r.isOk, isTrue);
      final b = (await repo.fetchPage()).valueOrNull!.items.single;
      expect(b.title, 'Keep');
      expect(b.description, 'Desc');
      expect(b.imageUrl, 'https://img');
      expect(b.siteName, 'Site');
      expect(b.metadataStatus, MetadataStatus.complete);
      expect(b.metadataAttempts, 1);

      await repo.applyMetadata(
        id: 'a',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 2,
          description: 'Other',
        ),
      );
      final again = (await repo.fetchPage()).valueOrNull!.items.single;
      expect(again.description, 'Desc');
      expect(again.metadataAttempts, 2);
    },
  );

  test('applyMetadata on a missing id is NotFound', () async {
    final r = await repo.applyMetadata(
      id: 'ghost',
      patch: const MetadataPatch(status: MetadataStatus.failed, attempts: 3),
    );
    expect(r.failureOrNull, isA<NotFound>());
  });

  test(
    'findNeedingMetadata filters by status and attempts, honours limit',
    () async {
      await repo.upsert(_bm('p0', createdAt: t0));
      await repo.upsert(_bm('p1', createdAt: t0, attempts: 2));
      await repo.upsert(_bm('p3', createdAt: t0, attempts: 3));
      await repo.upsert(
        _bm('done', createdAt: t0, status: MetadataStatus.complete),
      );
      final r = (await repo.findNeedingMetadata()).valueOrNull!;
      expect(r.map((b) => b.id).toSet(), {'p0', 'p1'});
      final limited = (await repo.findNeedingMetadata(limit: 1)).valueOrNull!;
      expect(limited, hasLength(1));
      final strict = (await repo.findNeedingMetadata(maxAttempts: 1))
          .valueOrNull!;
      expect(strict.map((b) => b.id), ['p0']);
    },
  );

  test('delete removes, and deleting a missing id is Ok', () async {
    await repo.upsert(_bm('a', createdAt: t0));
    expect((await repo.delete('a')).isOk, isTrue);
    expect((await repo.fetchPage()).valueOrNull!.items, isEmpty);
    expect((await repo.delete('a')).isOk, isTrue);
    expect((await repo.delete('never-existed')).isOk, isTrue);
  });

  test('restore re-creates exactly as it was', () async {
    final b = _bm('a', createdAt: t0, title: 'T', attempts: 2);
    await repo.upsert(b);
    await repo.delete('a');
    clock = DateTime.utc(2027);
    expect((await repo.restore(b)).isOk, isTrue);
    expect((await repo.fetchPage()).valueOrNull!.items.single, b);
  });

  test('bookmarks are isolated per uid', () async {
    await repo.upsert(_bm('a', createdAt: t0));
    final other = FirestoreBookmarkRepository(fake, 'u2', now: () => clock);
    expect((await other.fetchPage()).valueOrNull!.items, isEmpty);
  });

  test(
    'documents from a newer client with unknown values still load',
    () async {
      await fake.doc('users/u1/bookmarks/x').set({
        'url': 'https://n.com',
        'source': 'mastodon',
        'metadataStatus': 'v2-state',
        'createdAt': Timestamp.fromDate(t0),
        'future': 1,
      });
      final b = (await repo.fetchPage()).valueOrNull!.items.single;
      expect(b.source, BookmarkSource.web);
      expect(b.metadataStatus, MetadataStatus.pending);
    },
  );

  test('setFavorite(false) and setTags([]) remove the fields from the '
      'document; status is always written', () async {
    await repo.upsert(_bm('a', createdAt: t0));
    final ref = fake.doc('users/u1/bookmarks/a');
    await repo.setFavorite('a', true);
    await repo.setTags('a', ['x']);
    await repo.setStatus('a', BookmarkStatus.archived);
    var data = (await ref.get()).data()!;
    expect(data['isFavorite'], isTrue);
    expect(data['tags'], ['x']);
    expect(data['status'], 'archived');
    expect((data['createdAt'] as Timestamp).toDate().toUtc(), t0);
    await repo.setFavorite('a', false);
    await repo.setTags('a', const []);
    await repo.setStatus('a', BookmarkStatus.unread);
    data = (await ref.get()).data()!;
    expect(data.containsKey('isFavorite'), isFalse);
    expect(data.containsKey('tags'), isFalse);
    expect(data['status'], 'unread');
  });

  group('failures never throw', () {
    late _MockFirestore fs;
    late _MockCollection col;
    late _MockDoc doc;

    setUp(() {
      fs = _MockFirestore();
      col = _MockCollection();
      doc = _MockDoc();
      when(() => fs.collection(any())).thenReturn(col);
      when(() => col.doc(any())).thenReturn(doc);
    });

    FirestoreBookmarkRepository mockRepo({
      Duration grace = const Duration(milliseconds: 50),
    }) => FirestoreBookmarkRepository(
      fs,
      'u1',
      now: () => clock,
      localWriteGrace: grace,
    );

    FirebaseException ex(String code) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);

    final cases = <String, Matcher>{
      'permission-denied': isA<PermissionDenied>(),
      'unavailable': isA<Offline>(),
      'network-request-failed': isA<Offline>(),
      'unauthenticated': isA<Unauthenticated>(),
      'not-found': isA<NotFound>(),
      'aborted': isA<Unknown>(),
    };

    for (final entry in cases.entries) {
      test('delete maps ${entry.key}', () async {
        when(() => doc.delete()).thenAnswer((_) => Future.error(ex(entry.key)));
        final r = await mockRepo().delete('a');
        expect(r.failureOrNull, entry.value);
      });
    }

    test('thrown (not returned) errors are mapped', () async {
      when(() => fs.collection(any())).thenThrow(ex('permission-denied'));
      final r = await mockRepo().fetchPage();
      expect(r.failureOrNull, isA<PermissionDenied>());
      final w = await mockRepo().findNeedingMetadata();
      expect(w.failureOrNull, isA<PermissionDenied>());
    });

    test('watchBookmarks surfaces a Failure as a stream error', () async {
      when(() => fs.collection(any())).thenThrow(ex('permission-denied'));
      await expectLater(
        mockRepo().watchBookmarks(),
        emitsError(isA<PermissionDenied>()),
      );
    });

    test(
      'upsert while offline (read unavailable, write hangs) is Ok',
      () async {
        final missing = _MockSnap();
        when(() => missing.exists).thenReturn(false);
        var serverReads = 0;
        when(() => doc.get(any())).thenAnswer((inv) {
          final options = inv.positionalArguments.isEmpty
              ? null
              : inv.positionalArguments.first as GetOptions?;
          if (options?.source == Source.cache) return Future.value(missing);
          serverReads++;
          return Future.error(ex('unavailable'));
        });
        when(() => doc.set(any(), any()))
            .thenAnswer((_) => Completer<void>().future);
        when(() => doc.set(any())).thenAnswer((_) => Completer<void>().future);
        final b = _bm('a', createdAt: t0);
        final r = await mockRepo().upsert(b);
        expect(r.valueOrNull, b);
        expect(serverReads, 0);
      },
    );

    group('saves never wait on the server', () {
      late int serverReads;

      /// Serves [cached] for cache reads (null = not cached) and [server]
      /// for server reads (null = never answers, as on a flaky network).
      void reads({
        DocumentSnapshot<Map<String, dynamic>>? cached,
        DocumentSnapshot<Map<String, dynamic>>? server,
      }) {
        serverReads = 0;
        when(() => doc.get(any())).thenAnswer((inv) {
          final options = inv.positionalArguments.isEmpty
              ? null
              : inv.positionalArguments.first as GetOptions?;
          if (options?.source == Source.cache) {
            return cached == null
                ? Future.error(ex('unavailable'))
                : Future.value(cached);
          }
          serverReads++;
          return server == null
              ? Completer<DocumentSnapshot<Map<String, dynamic>>>().future
              : Future.value(server);
        });
      }

      _MockSnap stored({String? title, String? description}) {
        final s = _MockSnap();
        when(() => s.exists).thenReturn(true);
        when(() => s.id).thenReturn('a');
        when(s.data).thenReturn(
          BookmarkMapper.toMap(
            _bm(
              'a',
              createdAt: t0,
              title: title,
            ).copyWith(description: description),
          ),
        );
        return s;
      }

      test('an uncached new save is written at once', () async {
        reads();
        when(() => doc.set(any(), any()))
            .thenAnswer((_) => Completer<void>().future);
        final b = _bm('a', createdAt: t0);
        final r = await mockRepo()
            .upsert(b)
            .timeout(const Duration(seconds: 1));
        expect(r.valueOrNull, b);
        expect(serverReads, 0);
      });

      test('a cached duplicate only bumps updatedAt', () async {
        reads(cached: stored(title: 'Filled'));
        when(() => doc.update(any())).thenAnswer((_) async {});
        final r = await mockRepo()
            .upsert(_bm('a', createdAt: clock))
            .timeout(const Duration(seconds: 1));
        final b = r.valueOrNull!;
        expect(b.createdAt, t0);
        expect(b.title, 'Filled');
        expect(b.updatedAt, clock);
        expect(serverReads, 0);
        verifyNever(() => doc.set(any(), any()));
        final update =
            verify(() => doc.update(captureAny())).captured.single as Map;
        expect(update.keys, ['updatedAt']);
      });

      test('an uncached duplicate the server refuses to overwrite keeps its '
          'createdAt and metadata and only bumps updatedAt', () async {
        reads(server: stored(title: 'Server Title'));
        // The rules refuse a create over an existing document (its createdAt
        // differs), so the stored document is left as it was.
        when(() => doc.set(any(), any()))
            .thenAnswer((_) => Future.error(ex('permission-denied')));
        when(() => doc.update(any())).thenAnswer((_) async {});
        final r = await mockRepo().upsert(_bm('a', createdAt: clock));
        final b = r.valueOrNull!;
        expect(b.createdAt, t0);
        expect(b.title, 'Server Title');
        expect(b.updatedAt, clock);
        final update =
            verify(() => doc.update(captureAny())).captured.single as Map;
        expect(update.keys, ['updatedAt']);
      });

      test('a new save never overwrites fields it does not know', () async {
        reads();
        when(() => doc.set(any(), any())).thenAnswer((_) async {});
        await mockRepo().upsert(_bm('a', createdAt: t0));
        final captured = verify(() => doc.set(captureAny(), captureAny()))
            .captured;
        expect((captured.first as Map).containsKey('title'), isFalse);
        expect((captured.last as SetOptions).merge, isTrue);
      });

      test('applyMetadata fills null fields from the cached copy', () async {
        reads(cached: stored(title: 'Keep'));
        when(() => doc.update(any())).thenAnswer((_) async {});
        final r = await mockRepo()
            .applyMetadata(
              id: 'a',
              patch: const MetadataPatch(
                status: MetadataStatus.complete,
                attempts: 1,
                title: 'Overwrite?',
                description: 'Desc',
              ),
            )
            .timeout(const Duration(seconds: 1));
        expect(r.isOk, isTrue);
        expect(serverReads, 0);
        final update =
            verify(() => doc.update(captureAny())).captured.single as Map;
        expect(update.containsKey('title'), isFalse);
        expect(update['description'], 'Desc');
      });

      test('applyMetadata asks the server only when not cached', () async {
        reads(server: stored(description: 'Server'));
        when(() => doc.update(any())).thenAnswer((_) async {});
        final r = await mockRepo().applyMetadata(
          id: 'a',
          patch: const MetadataPatch(
            status: MetadataStatus.complete,
            attempts: 1,
            title: 'T',
            description: 'Other',
          ),
        );
        expect(r.isOk, isTrue);
        expect(serverReads, 1);
        final update =
            verify(() => doc.update(captureAny())).captured.single as Map;
        expect(update['title'], 'T');
        expect(update.containsKey('description'), isFalse);
      });

      test('setters on a cached doc update only their field and updatedAt, '
          'never read the server, and return while the write is pending '
          '(offline)', () async {
        reads(cached: stored(title: 'Keep'));
        when(() => doc.update(any()))
            .thenAnswer((_) => Completer<void>().future);
        final repo = mockRepo();
        const second = Duration(seconds: 1);
        expect(
          (await repo.setFavorite('a', true).timeout(second)).isOk,
          isTrue,
        );
        expect(
          (await repo.setStatus('a', BookmarkStatus.archived).timeout(second))
              .isOk,
          isTrue,
        );
        expect(
          (await repo.setTags('a', ['x', 'y']).timeout(second)).isOk,
          isTrue,
        );
        expect(serverReads, 0);
        verifyNever(() => doc.set(any(), any()));
        verifyNever(() => doc.set(any()));
        final updates = verify(() => doc.update(captureAny())).captured;
        final stamp = Timestamp.fromDate(clock);
        expect(updates, [
          {'isFavorite': true, 'updatedAt': stamp},
          {'status': 'archived', 'updatedAt': stamp},
          {
            'tags': ['x', 'y'],
            'updatedAt': stamp,
          },
        ]);
      });

      test('clearing removes the field (omitted when false / empty)', () async {
        reads(cached: stored());
        when(() => doc.update(any())).thenAnswer((_) async {});
        final repo = mockRepo();
        await repo.setFavorite('a', false);
        await repo.setTags('a', const []);
        final updates = verify(() => doc.update(captureAny())).captured;
        expect((updates[0] as Map)['isFavorite'], FieldValue.delete());
        expect((updates[1] as Map)['tags'], FieldValue.delete());
      });

      test('setters ask the server only when not cached; missing is '
          'NotFound and writes nothing', () async {
        reads(server: stored());
        when(() => doc.update(any())).thenAnswer((_) async {});
        expect((await mockRepo().setFavorite('a', true)).isOk, isTrue);
        expect(serverReads, 1);

        final missing = _MockSnap();
        when(() => missing.exists).thenReturn(false);
        reads(server: missing);
        clearInteractions(doc);
        reads(server: missing);
        for (final r in [
          await mockRepo().setFavorite('a', true),
          await mockRepo().setStatus('a', BookmarkStatus.archived),
          await mockRepo().setTags('a', ['t']),
        ]) {
          expect(r.failureOrNull, isA<NotFound>());
        }
        verifyNever(() => doc.update(any()));
      });

      test('setTags over the limits is InvalidInput without any I/O', () async {
        reads(cached: stored());
        final r = await mockRepo().setTags('a', [
          for (var i = 0; i < 21; i++) 't$i',
        ]);
        expect(r.failureOrNull, isA<InvalidInput>());
        verifyNever(() => doc.get(any()));
        verifyNever(() => doc.update(any()));
      });

      test('a setter the server refuses after the grace is reported once by '
          'waitForPendingWrites and per id by rejectedAmong, until the id is '
          'written again', () async {
        reads(cached: stored());
        final rejected = Completer<void>();
        when(() => doc.update(any())).thenAnswer((_) => rejected.future);
        when(() => fs.waitForPendingWrites()).thenAnswer((_) async {});
        final repo = mockRepo(grace: const Duration(milliseconds: 10));
        expect((await repo.setTags('a', ['t'])).isOk, isTrue);
        rejected.completeError(ex('permission-denied'));
        expect(
          (await repo.waitForPendingWrites()).failureOrNull,
          isA<PermissionDenied>(),
        );
        expect((await repo.waitForPendingWrites()).isOk, isTrue);
        expect((await repo.rejectedAmong(['a', 'b'])).valueOrNull, {'a'});

        when(() => doc.update(any())).thenAnswer((_) async {});
        await repo.setFavorite('a', true);
        expect((await repo.rejectedAmong(['a'])).valueOrNull, isEmpty);
      });
    });

    group('unsynced saves', () {
      _MockQueryDoc qdoc(String id, {required bool pending}) {
        final d = _MockQueryDoc();
        final meta = _MockMetadata();
        when(() => meta.hasPendingWrites).thenReturn(pending);
        when(() => d.metadata).thenReturn(meta);
        when(() => d.id).thenReturn(id);
        when(d.data).thenReturn({
          ...BookmarkMapper.toMap(_bm(id, createdAt: t0)),
          'savedFrom': 'share',
        });
        return d;
      }

      void cacheHolds(List<_MockQueryDoc> docs) {
        final snap = _MockQuerySnap();
        when(() => snap.docs).thenReturn(docs);
        when(() => col.get(any())).thenAnswer((inv) async {
          final options = inv.positionalArguments.first as GetOptions?;
          if (options?.source != Source.cache) {
            throw StateError('unsynced saves must come from the cache only');
          }
          return snap;
        });
      }

      test('countUnsynced counts cached docs with pending writes', () async {
        cacheHolds([
          qdoc('a', pending: true),
          qdoc('b', pending: false),
          qdoc('c', pending: true),
        ]);
        expect((await mockRepo().countUnsynced()).valueOrNull, 2);
      });

      test('exportUnsyncedToQueue queues only pending docs, tagged', () async {
        cacheHolds([qdoc('a', pending: true), qdoc('b', pending: false)]);
        final queue = InMemoryPendingQueue();
        final r = await mockRepo().exportUnsyncedToQueue(queue, uid: 'u1');
        expect(r.valueOrNull, 1);
        final entry = queue.entries.single;
        expect(entry.url, 'https://example.com/a');
        expect(entry.uid, 'u1');
        expect(entry.savedFrom, SavedFrom.share);
      });

      test('a failed cache read is an error and queues nothing', () async {
        when(() => col.get(any()))
            .thenAnswer((_) => Future.error(ex('unavailable')));
        final queue = InMemoryPendingQueue();
        final r = await mockRepo().exportUnsyncedToQueue(queue, uid: 'u1');
        expect(r.failureOrNull, isA<Offline>());
        expect(queue.entries, isEmpty);
        expect((await mockRepo().countUnsynced()).isOk, isFalse);
      });
    });

    test('a write the server rejects after the grace makes the next '
        'waitForPendingWrites fail once', () async {
      final missing = _MockSnap();
      when(() => missing.exists).thenReturn(false);
      when(() => doc.get(any())).thenAnswer((_) async => missing);
      final rejected = Completer<void>();
      when(() => doc.set(any(), any())).thenAnswer((_) => rejected.future);
      final repo = mockRepo(grace: const Duration(milliseconds: 10));
      final r = await repo.upsert(_bm('a', createdAt: t0));
      expect(r.isOk, isTrue);

      rejected.completeError(ex('permission-denied'));
      // Firestore resolves waitForPendingWrites even for rejected writes.
      when(() => fs.waitForPendingWrites()).thenAnswer((_) async {});
      final first = await repo.waitForPendingWrites();
      expect(first.failureOrNull, isA<PermissionDenied>());
      expect((await repo.waitForPendingWrites()).isOk, isTrue);
    });

    test(
      'a late rejection stays visible per id after ANOTHER waiter '
      'consumed the one-time report, until the id is written again',
      () async {
        final missing = _MockSnap();
        when(() => missing.exists).thenReturn(false);
        when(() => doc.get(any())).thenAnswer((_) async => missing);
        final rejected = Completer<void>();
        when(() => doc.set(any(), any())).thenAnswer((_) => rejected.future);
        when(() => fs.waitForPendingWrites()).thenAnswer((_) async {});
        final repo = mockRepo(grace: const Duration(milliseconds: 10));
        expect((await repo.upsert(_bm('a', createdAt: t0))).isOk, isTrue);
        rejected.completeError(ex('permission-denied'));

        // A sign-out flushing the same repository sees the report first.
        final other = await repo.waitForPendingWrites();
        expect(other.failureOrNull, isA<PermissionDenied>());
        // The migration's own wait no longer sees it...
        expect((await repo.waitForPendingWrites()).isOk, isTrue);
        // ...but its ids still tell, for as long as anyone asks.
        expect((await repo.rejectedAmong(['a', 'b'])).valueOrNull, {'a'});
        expect((await repo.rejectedAmong(['a'])).valueOrNull, {'a'});

        when(() => doc.set(any(), any())).thenAnswer((_) async {});
        await repo.upsert(_bm('a', createdAt: t0));
        expect((await repo.rejectedAmong(['a'])).valueOrNull, isEmpty);
      },
    );

    group('unconfirmed deletes', () {
      late InMemoryPendingDeletesStore deletes;

      setUp(() => deletes = InMemoryPendingDeletesStore());

      FirestoreBookmarkRepository withDeletes() => FirestoreBookmarkRepository(
        fs,
        'u1',
        now: () => clock,
        localWriteGrace: const Duration(milliseconds: 10),
        pendingDeletes: deletes,
      );

      void emptyCache() {
        final snap = _MockQuerySnap();
        when(() => snap.docs).thenReturn([]);
        when(() => col.get(any())).thenAnswer((_) async => snap);
      }

      test('an offline delete is recorded and counted as unsynced until the '
          'server confirms it', () async {
        emptyCache();
        final server = Completer<void>();
        when(() => doc.delete()).thenAnswer((_) => server.future);
        final repo = withDeletes();

        expect((await repo.delete('a')).isOk, isTrue);
        expect(await deletes.idsFor('u1'), {'a'});
        expect((await repo.countUnsynced()).valueOrNull, 1);

        server.complete();
        await pumpEventQueue();
        expect(await deletes.idsFor('u1'), isEmpty);
        expect((await repo.countUnsynced()).valueOrNull, 0);
      });

      test('a delete refused at once (while the record is being written) is '
          'reported, never an uncaught error, and not replayed', () async {
        when(() => doc.delete())
            .thenAnswer((_) => Future.error(ex('permission-denied')));
        final r = await withDeletes().delete('a');
        expect(r.failureOrNull, isA<PermissionDenied>());
        await pumpEventQueue();
        expect(await deletes.idsFor('u1'), isEmpty);
      });

      test('a delete the server refuses is not replayed', () async {
        final server = Completer<void>();
        when(() => doc.delete()).thenAnswer((_) => server.future);
        await withDeletes().delete('a');
        server.completeError(ex('permission-denied'));
        await pumpEventQueue();
        expect(await deletes.idsFor('u1'), isEmpty);
      });

      test('writing the id again (undo, re-save) cancels the pending delete, '
          'so a replay cannot remove it', () async {
        when(() => doc.delete()).thenAnswer((_) => Completer<void>().future);
        when(() => doc.set(any())).thenAnswer((_) => Completer<void>().future);
        final repo = withDeletes();
        await repo.delete('a');
        await repo.restore(_bm('a', createdAt: t0));
        expect(await deletes.idsFor('u1'), isEmpty);
      });

      test('replayPendingDeletes issues every recorded delete again', () async {
        await deletes.add('u1', 'a');
        await deletes.add('u1', 'b');
        await deletes.add('other', 'c');
        when(() => doc.delete()).thenAnswer((_) async {});
        final repo = withDeletes();

        final r = await repo.replayPendingDeletes();

        expect(r.valueOrNull, 2);
        verify(() => col.doc('a')).called(1);
        verify(() => col.doc('b')).called(1);
        verifyNever(() => col.doc('c'));
        await pumpEventQueue();
        expect(await deletes.idsFor('u1'), isEmpty);
        expect(await deletes.idsFor('other'), {'c'});
      });
    });

    test('a quick server rejection on write is reported', () async {
      final missing = _MockSnap();
      when(() => missing.exists).thenReturn(false);
      when(() => doc.get(any())).thenAnswer((_) => Future.value(missing));
      when(() => doc.get()).thenAnswer((_) => Future.value(missing));
      when(() => doc.set(any()))
          .thenAnswer((_) => Future.error(ex('permission-denied')));
      when(() => doc.set(any(), any()))
          .thenAnswer((_) => Future.error(ex('permission-denied')));
      final r = await mockRepo().upsert(_bm('a', createdAt: t0));
      expect(r.failureOrNull, isA<PermissionDenied>());
    });

    test('waitForPendingWrites times out as Offline', () async {
      when(() => fs.waitForPendingWrites())
          .thenAnswer((_) => Completer<void>().future);
      final r = await mockRepo().waitForPendingWrites(
        timeout: const Duration(milliseconds: 20),
      );
      expect(r.failureOrNull, isA<Offline>());
    });

    test('waitForPendingWrites resolves Ok when flushed', () async {
      when(() => fs.waitForPendingWrites()).thenAnswer((_) async {});
      expect((await mockRepo().waitForPendingWrites()).isOk, isTrue);
    });
  });
}
