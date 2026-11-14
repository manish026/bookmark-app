/// Test doubles for other packages' tests. Not for production use.
library;

import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';

/// Faithful in-memory [BookmarkRepository].
class InMemoryBookmarkRepository implements BookmarkRepository {
  /// Creates an empty repository. [now] stamps `updatedAt` on metadata.
  InMemoryBookmarkRepository({DateTime Function() now = DateTime.now})
    : _now = now;

  /// When set, [upsert] returns this failure without storing.
  Failure? upsertFailure;

  /// When set, [applyMetadata] returns this failure without changing data.
  Failure? applyMetadataFailure;

  /// When set, [delete] returns this failure.
  Failure? deleteFailure;

  /// When set, [waitForPendingWrites] returns this failure.
  Failure? waitForPendingWritesFailure;

  /// When set, [findNeedingMetadata] returns this failure.
  Failure? findFailure;

  final DateTime Function() _now;
  final _items = <String, Bookmark>{};
  final _changes = StreamController<void>.broadcast(sync: true);

  /// All stored bookmarks, newest first.
  List<Bookmark> get snapshot => _sorted();

  List<Bookmark> _sorted() => _items.values.toList()
    ..sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

  void _notify() => _changes.add(null);

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      Stream.multi((controller) {
        controller.add(_sorted().take(limit).toList());
        final sub = _changes.stream.listen(
          (_) => controller.add(_sorted().take(limit).toList()),
        );
        controller.onCancel = sub.cancel;
      });

  @override
  Future<Result<BookmarkPage>> fetchPage({
    Object? cursor,
    int limit = 50,
  }) async {
    final all = _sorted();
    final start = cursor is int ? cursor : 0;
    final end = (start + limit).clamp(0, all.length);
    return Result.ok(
      BookmarkPage(
        items: all.sublist(start.clamp(0, all.length), end),
        nextCursor: end < all.length ? end : null,
      ),
    );
  }

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    final failure = upsertFailure;
    if (failure != null) return Result.err(failure);
    final existing = _items[bookmark.id];
    final stored = existing == null
        ? bookmark
        : existing.copyWith(updatedAt: bookmark.updatedAt);
    _items[bookmark.id] = stored;
    _notify();
    return Result.ok(stored);
  }

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) async {
    final failure = applyMetadataFailure;
    if (failure != null) return Result.err(failure);
    final existing = _items[id];
    if (existing == null) return const Result.err(NotFound('No such bookmark'));
    _items[id] = existing.copyWith(
      title: existing.title ?? patch.title,
      description: existing.description ?? patch.description,
      imageUrl: existing.imageUrl ?? patch.imageUrl,
      siteName: existing.siteName ?? patch.siteName,
      metadataStatus: patch.status,
      metadataAttempts: patch.attempts,
      updatedAt: _now(),
    );
    _notify();
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    final failure = deleteFailure;
    if (failure != null) return Result.err(failure);
    if (_items.remove(id) != null) _notify();
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> restore(Bookmark bookmark) async {
    _items[bookmark.id] = bookmark;
    _notify();
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final failure = waitForPendingWritesFailure;
    return failure == null ? const Result.ok(null) : Result.err(failure);
  }

  @override
  Future<Result<List<Bookmark>>> findNeedingMetadata({
    int maxAttempts = 3,
    int limit = 10,
  }) async {
    final failure = findFailure;
    if (failure != null) return Result.err(failure);
    return Result.ok(
      _sorted()
          .where(
            (b) =>
                b.metadataStatus == MetadataStatus.pending &&
                b.metadataAttempts < maxAttempts,
          )
          .take(limit)
          .toList(),
    );
  }
}

/// [InMemoryBookmarkRepository] that behaves like Firestore's local cache:
/// while [offline], writes stay pending (only on this device), and
/// [clearLocalCache] deletes every pending write, as clearing Firestore's
/// persistence would.
class PendingWritesRepository extends InMemoryBookmarkRepository
    implements UnsyncedSaves {
  /// Creates an empty, online repository.
  PendingWritesRepository({super.now});

  /// Ids written while offline that the server has not received.
  final pendingIds = <String>{};

  /// When set, [countUnsynced] returns this failure.
  Failure? countFailure;

  /// When set, [exportUnsyncedToQueue] returns this failure.
  Failure? exportFailure;

  /// Called at the start of [exportUnsyncedToQueue].
  void Function()? onExport;

  bool _offline = false;

  /// Whether writes are held back. Going online delivers them.
  bool get offline => _offline;
  set offline(bool value) {
    _offline = value;
    if (!value) pendingIds.clear();
  }

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    final r = await super.upsert(bookmark);
    if (r.isOk && _offline) pendingIds.add(bookmark.id);
    return r;
  }

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (pendingIds.isNotEmpty) return const Result.err(Offline('Offline'));
    return super.waitForPendingWrites(timeout: timeout);
  }

  /// Drops every write the server has not received.
  void clearLocalCache() {
    for (final id in pendingIds.toList()) {
      unawaited(delete(id));
    }
    pendingIds.clear();
  }

  @override
  Future<Result<int>> countUnsynced() async {
    final failure = countFailure;
    if (failure != null) return Result.err(failure);
    return Result.ok(pendingIds.length);
  }

  @override
  Future<Result<int>> exportUnsyncedToQueue(
    PendingQueue queue, {
    required String uid,
  }) async {
    onExport?.call();
    final failure = exportFailure;
    if (failure != null) return Result.err(failure);
    final unsent = snapshot.where((b) => pendingIds.contains(b.id)).toList();
    for (final b in unsent) {
      await queue.enqueue(
        PendingShare(
          url: b.url,
          savedFrom: b.savedFrom,
          queuedAt: b.createdAt,
          uid: uid,
        ),
      );
    }
    return Result.ok(unsent.length);
  }
}

/// [MetadataFetcher] with scripted per-URL results that records its calls.
class FakeMetadataFetcher implements MetadataFetcher {
  /// Result for URLs without a script.
  Result<Metadata> fallback = const Result.err(
    MetadataUnavailable('not scripted'),
  );

  /// Every URL fetched, in order.
  final calls = <Uri>[];

  final _scripted = <String, Result<Metadata>>{};

  /// Scripts the result for [url] (compared as `Uri.toString()`).
  void script(String url, Result<Metadata> result) =>
      _scripted[Uri.parse(url).toString()] = result;

  @override
  Future<Result<Metadata>> fetch(Uri url) async {
    calls.add(url);
    return _scripted[url.toString()] ?? fallback;
  }
}

/// [PendingQueue] honouring the uid rules, with a settable native inbox.
class InMemoryPendingQueue implements PendingQueue {
  /// Queued entries in insertion order.
  final entries = <PendingShare>[];

  /// Simulated App Group inbox; emptied into [entries] by
  /// [drainNativeInbox].
  List<PendingShare> nativeInbox = [];

  /// Number of [drainNativeInbox] calls.
  int drainCalls = 0;

  @override
  Future<void> enqueue(PendingShare share) async => entries.add(share);

  @override
  Future<List<PendingShare>> entriesFor(String uid) async =>
      entries.where((e) => e.uid == uid || e.uid == null).toList();

  @override
  Future<int> countFor(String uid) async =>
      entries.where((e) => e.uid == uid).length;

  @override
  Future<void> remove(PendingShare share) async {
    final index = entries.indexOf(share);
    if (index >= 0) entries.removeAt(index);
  }

  @override
  Future<void> drainNativeInbox({String? uid}) async {
    drainCalls++;
    entries.addAll(nativeInbox);
    nativeInbox = [];
  }
}

/// [PromptStateStore] held in memory.
class InMemoryPromptStateStore implements PromptStateStore {
  /// Creates a store, optionally pre-filled with [state].
  InMemoryPromptStateStore([this.state = const SignInPromptState()]);

  /// The stored state.
  SignInPromptState state;

  @override
  Future<SignInPromptState> load() async => state;

  @override
  Future<void> save(SignInPromptState state) async => this.state = state;
}
