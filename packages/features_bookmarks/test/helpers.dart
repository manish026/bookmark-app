import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/testing.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final epoch = DateTime.utc(2026, 11, 14, 12);

Bookmark makeBookmark(
  String id, {
  String? url,
  String? title,
  String? description,
  String? imageUrl,
  String? siteName,
  BookmarkSource source = BookmarkSource.web,
  MetadataStatus status = MetadataStatus.complete,
  int attempts = 0,
  DateTime? createdAt,
  BookmarkStatus readState = BookmarkStatus.unread,
  bool isFavorite = false,
  List<String> tags = const [],
}) {
  final u = url ?? 'https://example.com/$id';
  return Bookmark(
    id: id,
    url: u,
    normalizedUrl: u,
    source: source,
    title: title,
    description: description,
    imageUrl: imageUrl,
    siteName: siteName,
    metadataStatus: status,
    metadataAttempts: attempts,
    status: readState,
    isFavorite: isFavorite,
    tags: tags,
    createdAt: createdAt ?? epoch,
    updatedAt: createdAt ?? epoch,
    savedFrom: SavedFrom.add,
  );
}

class FakeUrlOpener implements UrlOpener {
  final opened = <Uri>[];
  bool result = true;

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return result;
  }
}

class FakeLinkSharer implements LinkSharer {
  final shared = <Uri>[];

  @override
  Future<void> share(Uri url, {String? subject, Rect? origin}) async =>
      shared.add(url);
}

class FakeClipboardWriter implements ClipboardWriter {
  final written = <String>[];

  @override
  Future<void> writeText(String text) async => written.add(text);
}

class FakeClipboardReader implements ClipboardReader {
  String? text;

  @override
  Future<String?> readText() async => text;
}

class Harness {
  Harness({
    InMemoryBookmarkRepository? repo,
    FakeMetadataFetcher? fetcher,
    this.signedIn = true,
    this.accountLabel = 'reader@example.com',
    this.enrichmentEnabled = true,
    SignInPromptState promptState = const SignInPromptState(),
    DateTime Function()? now,
  }) : repo = repo ?? InMemoryBookmarkRepository(),
       fetcher = fetcher ?? FakeMetadataFetcher(),
       promptStore = InMemoryPromptStateStore(promptState),
       policy = SignInPromptPolicy(now: now ?? () => epoch);

  final bool signedIn;
  final String? accountLabel;
  final bool enrichmentEnabled;
  final InMemoryPromptStateStore promptStore;
  final SignInPromptPolicy policy;
  final clipboard = FakeClipboardReader();
  final clipboardWriter = FakeClipboardWriter();
  final sharer = FakeLinkSharer();
  int signInRequests = 0;

  final InMemoryBookmarkRepository repo;
  final FakeMetadataFetcher fetcher;
  final queue = InMemoryPendingQueue();
  final auth = FakeAuthRepository();
  final opener = FakeUrlOpener();
  static const uid = 'u1';

  Widget app(
    Widget home, {
    ThemeData? theme,
    Lessons? lessons,
    Topics? topics,
  }) => ProviderScope(
    overrides: [
      bookmarkRepositoryProvider.overrideWithValue(repo),
      metadataFetcherProvider.overrideWithValue(fetcher),
      lessonsProvider.overrideWithValue(lessons),
      topicsProvider.overrideWithValue(topics),
      pendingQueueProvider.overrideWithValue(queue),
      currentUidProvider.overrideWithValue(uid),
      signOutSafelyProvider.overrideWithValue(
        SignOutSafely(auth: auth, queue: queue, repository: repo),
      ),
      urlOpenerProvider.overrideWithValue(opener),
      isSignedInProvider.overrideWithValue(signedIn),
      accountLabelProvider.overrideWithValue(signedIn ? accountLabel : null),
      linkSharerProvider.overrideWithValue(sharer),
      clipboardWriterProvider.overrideWithValue(clipboardWriter),
      requestSignInProvider.overrideWithValue((_) async => signInRequests++),
      promptStateStoreProvider.overrideWithValue(promptStore),
      signInPromptPolicyProvider.overrideWithValue(policy),
      enrichmentEnabledProvider.overrideWithValue(enrichmentEnabled),
      clipboardReaderProvider.overrideWithValue(clipboard),
      bookmarkImageBuilderProvider.overrideWithValue(
        (context, url, placeholder) => SizedBox(key: ValueKey('img:$url')),
      ),
    ],
    child: MaterialApp(
      theme: theme ?? ThemeData(useMaterial3: true),
      home: home,
    ),
  );

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(app(home));
    await tester.pump();
    await tester.pump();
  }
}
