import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/share/share_intake.dart';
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
  late InMemoryBookmarkRepository local;
  late InMemoryPromptStateStore promptStore;
  late InMemoryUnsyncedAccountsStore unsyncedAccounts;
  late InMemorySkippedGuestLinksStore skippedLinks;

  setUp(() {
    nativeFetcher = FakeMetadataFetcher();
    repo = InMemoryBookmarkRepository();
    builtFor = [];
    local = InMemoryBookmarkRepository();
    promptStore = InMemoryPromptStateStore();
    unsyncedAccounts = InMemoryUnsyncedAccountsStore();
    skippedLinks = InMemorySkippedGuestLinksStore();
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
    localBookmarkRepository: local,
    promptStateStore: promptStore,
    unsyncedAccountsStore: unsyncedAccounts,
    skippedGuestLinksStore: skippedLinks,
  );

  for (final isWeb in [false, true]) {
    test('hands the device stores through (web: $isWeb)', () {
      final deps = build(isWeb: isWeb);

      expect(deps.localBookmarkRepository, same(local));
      expect(deps.promptStateStore, same(promptStore));
      expect(deps.unsyncedAccountsStore, same(unsyncedAccounts));
      expect(deps.skippedGuestLinksStore, same(skippedLinks));
      expect(builtFor, isEmpty);
    });
  }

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

    test('turns metadata fetching off', () {
      expect(build(isWeb: true).fetchMetadata, isFalse);
      expect(build(isWeb: false).fetchMetadata, isTrue);
    });

    test('hands the repository factory through untouched', () {
      final deps = build(isWeb: true);

      expect(deps.bookmarkRepositoryFactory('u1'), same(repo));
      expect(builtFor, ['u1']);
    });

    test('the web fetcher reports metadata as unavailable', () async {
      final deps = build(isWeb: true);

      final fetched = await deps.metadataFetcher.fetch(
        Uri.parse('https://example.com'),
      );

      expect(fetched.failureOrNull, isA<MetadataUnavailable>());
    });
  });
}
