import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Bookmark _bm(
  String id, {
  required DateTime createdAt,
  String? title,
  MetadataStatus status = MetadataStatus.pending,
}) => Bookmark(
  id: id,
  url: 'https://example.com/$id',
  normalizedUrl: 'https://example.com/$id',
  source: BookmarkSource.web,
  title: title,
  metadataStatus: status,
  metadataAttempts: 0,
  status: BookmarkStatus.unread,
  createdAt: createdAt,
  updatedAt: createdAt,
  savedFrom: SavedFrom.add,
);

/// Delegates to [inner] but fails every upsert after the first [allowed].
final class _FailingAfter implements BookmarkRepository {
  _FailingAfter(this.inner, this.allowed);
  final BookmarkRepository inner;
  final int allowed;
  int upserts = 0;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    if (upserts++ >= allowed) {
      return const Result.err(Offline('network down'));
    }
    return inner.upsert(bookmark);
  }

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      inner.watchBookmarks(limit: limit);
  @override
  Future<Result<BookmarkPage>> fetchPage({Object? cursor, int limit = 50}) =>
      inner.fetchPage(cursor: cursor, limit: limit);
  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) => inner.applyMetadata(id: id, patch: patch);
  @override
  Future<Result<void>> applySummary({
    required String id,
    required SummaryPatch patch,
  }) => inner.applySummary(id: id, patch: patch);

  @override
  Future<Result<void>> setFavorite(String id, bool value) =>
      inner.setFavorite(id, value);
  @override
  Future<Result<void>> setStatus(String id, BookmarkStatus status) =>
      inner.setStatus(id, status);
  @override
  Future<Result<void>> setTags(String id, List<String> tags) =>
      inner.setTags(id, tags);
  @override
  Future<Result<void>> delete(String id) => inner.delete(id);
  @override
  Future<Result<void>> restore(Bookmark bookmark) => inner.restore(bookmark);
  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) => inner.waitForPendingWrites(timeout: timeout);
  @override
  Future<Result<List<Bookmark>>> findNeedingMetadata({
    int maxAttempts = 3,
    int limit = 10,
  }) => inner.findNeedingMetadata(maxAttempts: maxAttempts, limit: limit);
  @override
  Future<Result<Set<String>>> rejectedAmong(Iterable<String> ids) =>
      inner.rejectedAmong(ids);
}

/// FakeFirebaseFirestore applies writes immediately but does not implement
/// waitForPendingWrites; model "everything is flushed" explicitly.
class FlushedFakeFirestore extends FakeFirebaseFirestore {
  @override
  Future<void> waitForPendingWrites() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime.utc(2026, 11, 1, 10);
  final tNow = DateTime.utc(2026, 11, 14, 12);
  late LocalBookmarkRepository local;
  late FlushedFakeFirestore fake;
  late FirestoreBookmarkRepository remote;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    local = LocalBookmarkRepository(now: () => tNow);
    fake = FlushedFakeFirestore();
    remote = FirestoreBookmarkRepository(fake, 'u1', now: () => tNow);
  });

  Future<List<Bookmark>> ids(BookmarkRepository r) async =>
      (await r.fetchPage(limit: 100)).valueOrNull!.items;

  test(
    'new items keep their local createdAt; local store is emptied',
    () async {
      await local.upsert(_bm('a', createdAt: t0));
      await local.upsert(
        _bm('b', createdAt: t0.add(const Duration(days: 2)), title: 'B'),
      );
      final r = await MigrateGuestBookmarks(local: local, remote: remote)();
      expect(r.valueOrNull, 2);
      final remoteItems = {for (final b in await ids(remote)) b.id: b};
      expect(remoteItems.keys.toSet(), {'a', 'b'});
      expect(remoteItems['a']!.createdAt, t0);
      expect(remoteItems['b']!.createdAt, t0.add(const Duration(days: 2)));
      expect(remoteItems['b']!.title, 'B');
      expect(await ids(local), isEmpty);
    },
  );

  test('an existing remote doc keeps its createdAt and filled metadata, '
      'and ids dedupe', () async {
    final remoteOriginal = _bm(
      'a',
      createdAt: DateTime.utc(2026, 1, 1),
      title: 'Remote title',
      status: MetadataStatus.complete,
    );
    await remote.upsert(remoteOriginal);
    await local.upsert(_bm('a', createdAt: t0, title: 'Local title'));
    await local.upsert(_bm('c', createdAt: t0));
    final r = await MigrateGuestBookmarks(local: local, remote: remote)();
    expect(r.isOk, isTrue);
    final items = {for (final b in await ids(remote)) b.id: b};
    expect(items.keys.toSet(), {'a', 'c'});
    expect(items['a']!.createdAt, DateTime.utc(2026, 1, 1));
    expect(items['a']!.title, 'Remote title');
    expect(items['a']!.metadataStatus, MetadataStatus.complete);
    expect(await ids(local), isEmpty);
  });

  test('new remote docs carry favourite, tags and status; an existing '
      'remote doc keeps its own (only updatedAt is bumped)', () async {
    await remote.upsert(_bm('a', createdAt: DateTime.utc(2026, 1, 1)));
    await remote.setTags('a', ['remote']);
    await local.upsert(_bm('a', createdAt: t0));
    await local.upsert(_bm('n', createdAt: t0));
    for (final id in ['a', 'n']) {
      await local.setFavorite(id, true);
      await local.setTags(id, ['work', 'read later']);
      await local.setStatus(id, BookmarkStatus.archived);
    }
    final r = await MigrateGuestBookmarks(local: local, remote: remote)();
    expect(r.valueOrNull, 2);
    final items = {for (final b in await ids(remote)) b.id: b};
    expect(items['n']!.isFavorite, isTrue);
    expect(items['n']!.tags, ['work', 'read later']);
    expect(items['n']!.status, BookmarkStatus.archived);
    expect(items['n']!.createdAt, t0);
    final doc = (await fake.doc('users/u1/bookmarks/n').get()).data()!;
    expect(doc['isFavorite'], isTrue);
    expect(doc['tags'], ['work', 'read later']);
    expect(doc['status'], 'archived');
    expect(items['a']!.isFavorite, isFalse);
    expect(items['a']!.tags, ['remote']);
    expect(items['a']!.status, BookmarkStatus.unread);
    expect(items['a']!.createdAt, DateTime.utc(2026, 1, 1));
    expect(await ids(local), isEmpty);
  });

  test('a remote failure after N upserts leaves ALL local items', () async {
    for (var i = 0; i < 4; i++) {
      await local.upsert(_bm('i$i', createdAt: t0.add(Duration(hours: i))));
    }
    final flaky = _FailingAfter(remote, 2);
    final r = await MigrateGuestBookmarks(local: local, remote: flaky)();
    expect(r.failureOrNull, isA<Offline>());
    expect((await ids(local)).map((b) => b.id).toSet(), {
      'i0',
      'i1',
      'i2',
      'i3',
    });
    expect(await ids(remote), hasLength(2));
  });

  test('retrying after a failure completes without duplicates', () async {
    for (var i = 0; i < 3; i++) {
      await local.upsert(_bm('i$i', createdAt: t0.add(Duration(hours: i))));
    }
    await MigrateGuestBookmarks(
      local: local,
      remote: _FailingAfter(remote, 1),
    )();
    final r = await MigrateGuestBookmarks(local: local, remote: remote)();
    expect(r.valueOrNull, 3);
    expect(await ids(remote), hasLength(3));
    expect(await ids(local), isEmpty);
  });
}
