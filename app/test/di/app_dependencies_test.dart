import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/share/share_intake.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoShares implements ShareIntake {
  @override
  Future<String?> getInitialShare() async => null;

  @override
  Stream<String> get onShare => const Stream.empty();
}

void main() {
  late FakeMetadataFetcher nativeFetcher;
  late InMemoryBookmarkRepository repo;
  late List<String> builtFor;

  setUp(() {
    nativeFetcher = FakeMetadataFetcher();
    repo = InMemoryBookmarkRepository();
    builtFor = [];
  });

  AppDependencies build({required bool isWeb}) => AppDependencies.forPlatform(
    isWeb: isWeb,
    authRepository: FakeAuthRepository(),
    pendingQueue: InMemoryPendingQueue(),
    nativeMetadataFetcher: () => nativeFetcher,
    bookmarkRepositoryFactory: (uid) {
      builtFor.add(uid);
      return repo;
    },
    shareIntake: _NoShares.new,
  );

  group('native', () {
    test('uses the native fetcher, share intake and enrichment', () {
      final deps = build(isWeb: false);

      expect(deps.metadataFetcher, same(nativeFetcher));
      expect(deps.shareIntake, isNotNull);
      expect(deps.enrichmentEnabled, isTrue);
      expect(deps.bookmarkRepositoryFactory('u1'), same(repo));
    });
  });

  group('web', () {
    test('has no share intake and no enrichment', () {
      final deps = build(isWeb: true);

      expect(deps.shareIntake, isNull);
      expect(deps.enrichmentEnabled, isFalse);
    });

    test('never builds the repository until asked for a uid', () {
      build(isWeb: true);

      expect(builtFor, isEmpty);
    });

    test('saves stay pending and nothing is fetched', () async {
      final deps = build(isWeb: true);
      final save = SaveBookmark(
        repository: deps.bookmarkRepositoryFactory('u1'),
        metadata: deps.metadataFetcher,
      );

      final result = await save('https://example.com/a', SavedFrom.add);

      expect(result.isOk, isTrue);
      expect(nativeFetcher.calls, isEmpty);
      expect(repo.snapshot.single.metadataStatus, MetadataStatus.pending);
      expect(repo.snapshot.single.metadataAttempts, 0);
      expect(repo.snapshot.single.title, isNull);
    });

    test('the web fetcher reports metadata as unavailable', () async {
      final deps = build(isWeb: true);

      final fetched = await deps.metadataFetcher.fetch(
        Uri.parse('https://example.com'),
      );

      expect(fetched.failureOrNull, isA<MetadataUnavailable>());
    });

    test('the web repository delegates everything but metadata', () async {
      final web = build(isWeb: true).bookmarkRepositoryFactory('u1');
      final saved = await SaveBookmark(
        repository: repo,
        metadata: nativeFetcher,
      )('https://example.com/a', SavedFrom.add);
      final bookmark = saved.valueOrNull!;

      expect((await web.fetchPage()).valueOrNull!.items, hasLength(1));
      expect(await web.watchBookmarks().first, hasLength(1));
      expect((await web.findNeedingMetadata()).valueOrNull, isEmpty);
      expect((await web.waitForPendingWrites()).isOk, isTrue);
      expect((await web.delete(bookmark.id)).isOk, isTrue);
      expect(repo.snapshot, isEmpty);
      expect((await web.restore(bookmark)).isOk, isTrue);
      expect(repo.snapshot, hasLength(1));
    });
  });
}
