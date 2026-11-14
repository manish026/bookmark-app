import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

/// Records every setTags call.
class _TagSpy extends InMemoryBookmarkRepository {
  final calls = <List<String>>[];

  @override
  Future<Result<void>> setTags(String id, List<String> tags) {
    calls.add(tags);
    return super.setTags(id, tags);
  }
}

void main() {
  final later = t0.add(const Duration(hours: 3));
  late InMemoryBookmarkRepository repo;
  late Bookmark b;

  setUp(() async {
    repo = InMemoryBookmarkRepository(now: () => later);
    b = bookmark('https://a.com/', title: 'T');
    await repo.upsert(b);
  });

  group('SetFavorite', () {
    test('sets and clears the flag, bumping updatedAt only', () async {
      expect((await SetFavorite(repo)(b.id, true)).isOk, isTrue);
      expect(
        repo.snapshot.single,
        b.copyWith(isFavorite: true, updatedAt: later),
      );
      expect((await SetFavorite(repo)(b.id, false)).isOk, isTrue);
      expect(repo.snapshot.single, b.copyWith(updatedAt: later));
    });

    test('missing id is NotFound', () async {
      final r = await SetFavorite(repo)('ghost', true);
      expect(r.failureOrNull, isA<NotFound>());
    });

    test('passes a repository failure through', () async {
      repo.setFailure = const Offline('x');
      expect(
        (await SetFavorite(repo)(b.id, true)).failureOrNull,
        const Offline('x'),
      );
      expect(repo.snapshot.single.isFavorite, isFalse);
    });
  });

  group('SetBookmarkStatus', () {
    test('archive and restore (to unread)', () async {
      final set = SetBookmarkStatus(repo);
      expect((await set(b.id, BookmarkStatus.archived)).isOk, isTrue);
      expect(repo.snapshot.single.status, BookmarkStatus.archived);
      expect((await set(b.id, BookmarkStatus.unread)).isOk, isTrue);
      expect(repo.snapshot.single.status, BookmarkStatus.unread);
      expect((await set(b.id, BookmarkStatus.read)).isOk, isTrue);
      expect(
        repo.snapshot.single,
        b.copyWith(status: BookmarkStatus.read, updatedAt: later),
      );
    });

    test('missing id is NotFound', () async {
      expect(
        (await SetBookmarkStatus(repo)(
          'ghost',
          BookmarkStatus.archived,
        )).failureOrNull,
        isA<NotFound>(),
      );
    });
  });

  group('SetTags', () {
    test('normalises before storing', () async {
      final spy = _TagSpy();
      await spy.upsert(b);
      final r = await SetTags(spy)(b.id, [
        ' #Work ',
        'work',
        'Read, Later',
        '',
      ]);
      expect(r.isOk, isTrue);
      expect(spy.calls, [
        ['work', 'read later'],
      ]);
      expect(spy.snapshot.single.tags, ['work', 'read later']);
    });

    test('an empty or all-invalid list clears the tags', () async {
      await SetTags(repo)(b.id, ['a']);
      expect(repo.snapshot.single.tags, ['a']);
      expect((await SetTags(repo)(b.id, ['', '#', 'x' * 41])).isOk, isTrue);
      expect(repo.snapshot.single.tags, isEmpty);
      await SetTags(repo)(b.id, ['a']);
      expect((await SetTags(repo)(b.id, const [])).isOk, isTrue);
      expect(repo.snapshot.single.tags, isEmpty);
    });

    test('more than 20 raw tags are capped, never rejected', () async {
      final r = await SetTags(repo)(b.id, [for (var i = 0; i < 25; i++) 't$i']);
      expect(r.isOk, isTrue);
      expect(repo.snapshot.single.tags, [for (var i = 0; i < 20; i++) 't$i']);
    });

    test('missing id is NotFound', () async {
      expect(
        (await SetTags(repo)('ghost', ['a'])).failureOrNull,
        isA<NotFound>(),
      );
    });
  });

  group('InMemoryBookmarkRepository setters', () {
    test('reject more than 20 tags or a tag over 40 chars, before the '
        'existence check', () async {
      final tooMany = [for (var i = 0; i < 21; i++) 't$i'];
      expect(
        (await repo.setTags(b.id, tooMany)).failureOrNull,
        isA<InvalidInput>(),
      );
      expect(
        (await repo.setTags(b.id, ['x' * 41])).failureOrNull,
        isA<InvalidInput>(),
      );
      expect(
        (await repo.setTags('ghost', tooMany)).failureOrNull,
        isA<InvalidInput>(),
      );
      expect(repo.snapshot.single.tags, isEmpty);
      expect(
        (await repo.setTags(b.id, [
          for (var i = 0; i < 20; i++) 'x' * 40,
        ])).isOk,
        isTrue,
      );
    });

    test('stores tags exactly as given (no normalisation)', () async {
      await repo.setTags(b.id, ['B', 'a', 'B']);
      expect(repo.snapshot.single.tags, ['B', 'a', 'B']);
    });

    test('notify watchers', () async {
      final seen = <List<Bookmark>>[];
      final sub = repo.watchBookmarks().listen(seen.add);
      await repo.setFavorite(b.id, true);
      await repo.setStatus(b.id, BookmarkStatus.archived);
      await repo.setTags(b.id, ['x']);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(seen.length, 4);
      expect(seen.last.single.tags, ['x']);
      expect(seen.last.single.isFavorite, isTrue);
      expect(seen.last.single.status, BookmarkStatus.archived);
    });

    test('a new write clears an earlier late rejection of that id', () async {
      final c = bookmark('https://c.com/');
      await repo.upsert(c);
      repo.rejectLater[c.id] = const PermissionDenied('rules');
      await repo.upsert(c);
      expect((await repo.rejectedAmong([c.id])).valueOrNull, {c.id});
      await repo.setFavorite(c.id, true);
      expect((await repo.rejectedAmong([c.id])).valueOrNull, isEmpty);
    });
  });

  group('re-saving an existing link keeps favourite, tags and status', () {
    test('SaveBookmark dedupe', () async {
      final save = SaveBookmark(
        repository: repo,
        metadata: FakeMetadataFetcher(),
        fetchMetadata: false,
        now: () => later,
      );
      await repo.setFavorite(b.id, true);
      await repo.setTags(b.id, ['keep']);
      await repo.setStatus(b.id, BookmarkStatus.archived);
      final stored = (await save(b.url, SavedFrom.share)).valueOrNull!;
      expect(stored.isFavorite, isTrue);
      expect(stored.tags, ['keep']);
      expect(stored.status, BookmarkStatus.archived);
      expect(repo.snapshot.single.isFavorite, isTrue);
      expect(repo.snapshot.single.tags, ['keep']);
      expect(repo.snapshot.single.status, BookmarkStatus.archived);
      expect(repo.snapshot.single.createdAt, t0);
    });
  });
}
