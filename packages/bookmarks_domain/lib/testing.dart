/// Test doubles for other packages' tests. Not for production use.
library;

import 'dart:async';

import 'dart:typed_data';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';

/// Faithful in-memory [BookmarkRepository].
class InMemoryBookmarkRepository implements BookmarkRepository {
  /// Creates an empty repository. [now] stamps `updatedAt` on metadata,
  /// favourite, status and tag changes.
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

  /// When set, [setFavorite], [setStatus] and [setTags] return this failure
  /// without changing data.
  Failure? setFailure;

  /// Ids whose next upsert is accepted locally but refused by the server
  /// later, as a Firestore write queued offline that the rules reject: the
  /// item is not stored, the next [waitForPendingWrites] fails once with the
  /// failure, and [rejectedAmong] reports the id until it is written again.
  final rejectLater = <String, Failure>{};

  /// Timeout of every [waitForPendingWrites] call, in order.
  final waitTimeouts = <Duration>[];

  final _rejected = <String, Failure>{};
  final _unreported = <Failure>[];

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
    if (cursor != null && cursor is! int) {
      return const Result.err(Unknown('Invalid page cursor'));
    }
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
    _rejected.remove(bookmark.id);
    final late = rejectLater[bookmark.id];
    if (late != null) {
      _rejected[bookmark.id] = late;
      _unreported.add(late);
      return Result.ok(bookmark);
    }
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
  Future<Result<void>> applySummary({
    required String id,
    required SummaryPatch patch,
  }) async {
    final invalid = checkTagLimits(patch.tags);
    if (invalid != null) return Result.err(invalid);
    return _set(id, patch.applyTo);
  }

  @override
  Future<Result<void>> setFavorite(String id, bool value) =>
      _set(id, (b) => b.copyWith(isFavorite: value));

  @override
  Future<Result<void>> setStatus(String id, BookmarkStatus status) =>
      _set(id, (b) => b.copyWith(status: status));

  @override
  Future<Result<void>> setTags(String id, List<String> tags) async {
    final invalid = checkTagLimits(tags);
    if (invalid != null) return Result.err(invalid);
    return _set(id, (b) => b.copyWith(tags: tags));
  }

  Future<Result<void>> _set(
    String id,
    Bookmark Function(Bookmark) change,
  ) async {
    final failure = setFailure;
    if (failure != null) return Result.err(failure);
    final existing = _items[id];
    if (existing == null) return const Result.err(NotFound('No such bookmark'));
    _rejected.remove(id);
    _items[id] = change(existing).copyWith(updatedAt: _now());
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
    _rejected.remove(bookmark.id);
    _items[bookmark.id] = bookmark;
    _notify();
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    waitTimeouts.add(timeout);
    final failure = waitForPendingWritesFailure;
    if (failure != null) return Result.err(failure);
    if (_unreported.isEmpty) return const Result.ok(null);
    final first = _unreported.first;
    _unreported.clear();
    return Result.err(first);
  }

  @override
  Future<Result<Set<String>>> rejectedAmong(Iterable<String> ids) async =>
      Result.ok({
        for (final id in ids)
          if (_rejected.containsKey(id)) id,
      });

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
/// while [offline], writes and deletes stay pending (only on this device),
/// and [clearLocalCache] drops every pending write (the server never got
/// them) and undoes every pending delete (the server still has the item),
/// as clearing Firestore's persistence would. Unconfirmed deletes are
/// recorded in [deletes] for [uid], like the Firestore repository does.
class PendingWritesRepository extends InMemoryBookmarkRepository
    implements UnsyncedSaves {
  /// Creates an empty, online repository.
  PendingWritesRepository({
    super.now,
    PendingDeletesStore? deletes,
    this.uid = 'test-uid',
  }) : deletes = deletes ?? InMemoryPendingDeletesStore();

  /// Unconfirmed deletes, shared with whatever replays them.
  final PendingDeletesStore deletes;

  /// The account this store belongs to.
  final String uid;

  /// Ids written while offline that the server has not received.
  final pendingIds = <String>{};

  /// Items deleted while offline, as the server still has them.
  final _pendingDeleted = <String, Bookmark>{};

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
    if (value) return;
    pendingIds.clear();
    for (final id in _pendingDeleted.keys.toList()) {
      unawaited(deletes.remove(uid, id));
    }
    _pendingDeleted.clear();
  }

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    await deletes.remove(uid, bookmark.id);
    _pendingDeleted.remove(bookmark.id);
    final r = await super.upsert(bookmark);
    if (r.isOk && _offline) pendingIds.add(bookmark.id);
    return r;
  }

  @override
  Future<Result<void>> restore(Bookmark bookmark) async {
    await deletes.remove(uid, bookmark.id);
    _pendingDeleted.remove(bookmark.id);
    final r = await super.restore(bookmark);
    if (r.isOk && _offline) pendingIds.add(bookmark.id);
    return r;
  }

  @override
  Future<Result<void>> delete(String id) async {
    final existing = snapshot.where((b) => b.id == id).firstOrNull;
    final r = await super.delete(id);
    if (!r.isOk || !_offline) return r;
    await deletes.add(uid, id);
    // An item written offline never reached the server: nothing comes back.
    final serverHasIt = !pendingIds.remove(id);
    if (existing != null && serverHasIt) {
      _pendingDeleted.putIfAbsent(id, () => existing);
    }
    return r;
  }

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (pendingIds.isNotEmpty || _pendingDeleted.isNotEmpty) {
      waitTimeouts.add(timeout);
      return const Result.err(Offline('Offline'));
    }
    return super.waitForPendingWrites(timeout: timeout);
  }

  /// Drops every write the server has not received and brings back every
  /// item whose delete it has not received.
  void clearLocalCache() {
    for (final id in pendingIds.toList()) {
      unawaited(super.delete(id));
    }
    pendingIds.clear();
    for (final b in _pendingDeleted.values) {
      unawaited(super.restore(b));
    }
    _pendingDeleted.clear();
  }

  @override
  Future<Result<int>> countUnsynced() async {
    final failure = countFailure;
    if (failure != null) return Result.err(failure);
    return Result.ok(pendingIds.length + (await deletes.idsFor(uid)).length);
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

  @override
  Future<Result<int>> replayPendingDeletes() async {
    final ids = await deletes.idsFor(uid);
    for (final id in ids) {
      final r = await delete(id);
      if (!r.isOk) return Result.err(r.failureOrNull!);
      if (!_offline) await deletes.remove(uid, id);
    }
    return Result.ok(ids.length);
  }
}

/// [UnsyncedAccountsStore] held in memory.
class InMemoryUnsyncedAccountsStore implements UnsyncedAccountsStore {
  /// Marked uids.
  final uids = <String>{};

  @override
  Future<Set<String>> load() async => {...uids};

  @override
  Future<void> add(String uid) async => uids.add(uid);

  @override
  Future<void> remove(String uid) async => uids.remove(uid);
}

/// [PendingDeletesStore] held in memory.
class InMemoryPendingDeletesStore implements PendingDeletesStore {
  /// Unconfirmed deletes per uid.
  final byUid = <String, Set<String>>{};

  @override
  Future<Set<String>> idsFor(String uid) async => {...?byUid[uid]};

  @override
  Future<void> add(String uid, String id) async =>
      (byUid[uid] ??= <String>{}).add(id);

  @override
  Future<void> remove(String uid, String id) async {
    final ids = byUid[uid];
    if (ids == null) return;
    ids.remove(id);
    if (ids.isEmpty) byUid.remove(uid);
  }
}

/// [SkippedGuestLinksStore] held in memory.
class InMemorySkippedGuestLinksStore implements SkippedGuestLinksStore {
  /// Remembered ids.
  Set<String> ids = {};

  /// Number of [save] calls.
  int saves = 0;

  @override
  Future<Set<String>> load() async => {...ids};

  @override
  Future<void> save(Set<String> ids) async {
    saves++;
    this.ids = {...ids};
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

/// [LessonService] with settable results.
class FakeLessonService implements LessonService {
  /// Result of [write]; null writes three parts in the asked language.
  Result<Lesson>? written;

  /// Result of [speak]; null speaks one byte.
  Result<Uint8List>? spoken;

  /// While set, [speak] waits for it.
  Completer<void>? speechGate;

  /// Languages asked for, in order.
  final writes = <LessonLanguage>[];

  /// Texts spoken, in order.
  final speaks = <String>[];

  @override
  Future<Result<Lesson>> write(
    Bookmark bookmark,
    LessonLanguage language,
  ) async {
    writes.add(language);
    return written ??
        Result.ok(
          Lesson(
            language: language,
            parts: [
              for (final n in ['one', 'two', 'three', 'four'])
                LessonPart(text: '${language.name} $n', signature: 's'),
            ],
            tags: const ['AI'],
          ),
        );
  }

  @override
  Future<Result<Uint8List>> speak(
    LessonPart part,
    LessonLanguage language,
  ) async {
    speaks.add(part.text);
    await speechGate?.future;
    return spoken ?? Result.ok(Uint8List(1));
  }
}

/// [LessonStore] in memory; the path of speech is `id/language/part`.
class InMemoryLessonStore implements LessonStore {
  /// Lessons by `id/language`.
  final lessons = <String, Lesson>{};

  /// Paths of stored speech.
  final audioPaths = <String>{};

  /// Places by `id/language`.
  final places = <String, LessonPlace>{};

  /// The chosen language.
  LessonLanguage? chosen;

  String _key(String id, LessonLanguage language) => '$id/${language.name}';

  @override
  Future<Lesson?> lesson(String bookmarkId, LessonLanguage language) async =>
      lessons[_key(bookmarkId, language)];

  @override
  Future<void> saveLesson(String bookmarkId, Lesson lesson) async {
    final key = _key(bookmarkId, lesson.language);
    lessons[key] = lesson;
    audioPaths.removeWhere((p) => p.startsWith('$key/'));
  }

  @override
  Future<String?> audio(
    String bookmarkId,
    LessonLanguage language,
    int part,
  ) async {
    final path = '${_key(bookmarkId, language)}/$part';
    return audioPaths.contains(path) ? path : null;
  }

  @override
  Future<String> saveAudio(
    String bookmarkId,
    LessonLanguage language,
    int part,
    Uint8List bytes,
  ) async {
    final path = '${_key(bookmarkId, language)}/$part';
    audioPaths.add(path);
    return path;
  }

  @override
  Future<LessonPlace?> place(
    String bookmarkId,
    LessonLanguage language,
  ) async => places[_key(bookmarkId, language)];

  @override
  Future<void> savePlace(
    String bookmarkId,
    LessonLanguage language,
    LessonPlace place,
  ) async => places[_key(bookmarkId, language)] = place;

  @override
  Future<LessonLanguage?> language() async => chosen;

  @override
  Future<void> saveLanguage(LessonLanguage language) async => chosen = language;

  @override
  Future<void> delete(String bookmarkId) async {
    bool mine(String key) => key.startsWith('$bookmarkId/');
    lessons.removeWhere((k, _) => mine(k));
    places.removeWhere((k, _) => mine(k));
    audioPaths.removeWhere(mine);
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

/// [TopicService] with set answers that records what it is asked.
class FakeTopicService implements TopicService {
  /// Result of [group]; by default all links are one topic.
  Result<List<LinkGroup>>? groups;

  /// Failures of [notes], by bookmark id.
  final unreadable = <String, Failure>{};

  /// Result of [combine]; null writes one part per source.
  Result<Lesson>? combined;

  /// Ids offered for grouping, per call.
  final grouped = <List<String>>[];

  /// Ids read, in order.
  final read = <String>[];

  /// Ids combined, per call.
  final pieces = <List<String>>[];

  @override
  Future<Result<List<LinkGroup>>> group(List<Bookmark> links) async {
    final ids = [for (final l in links) l.id];
    grouped.add(ids);
    return groups ?? Result.ok([(en: 'Maize', hi: 'मक्का', links: ids)]);
  }

  @override
  Future<Result<String>> notes(Bookmark link) async {
    read.add(link.id);
    final failure = unreadable[link.id];
    return failure == null
        ? Result.ok('notes ${link.id}')
        : Result.err(failure);
  }

  @override
  Future<Result<Lesson>> combine(
    List<LinkNotes> sources,
    LessonLanguage language,
  ) async {
    pieces.add([for (final s in sources) s.link.id]);
    return combined ??
        Result.ok(
          Lesson(
            language: language,
            title: 'All about maize',
            parts: [
              for (final (i, s) in sources.indexed)
                LessonPart(
                  text: 'text ${s.link.id}',
                  signature: 's',
                  heading: 'About ${s.link.id}',
                  refs: [i],
                ),
            ],
          ),
        );
  }
}

/// [TopicStore] in memory.
class InMemoryTopicStore implements TopicStore {
  /// Topics stored.
  FoundTopics? found;

  /// Notes by bookmark id.
  final kept = <String, String>{};

  @override
  Future<FoundTopics?> topics() async => found;

  @override
  Future<void> saveTopics(FoundTopics found) async => this.found = found;

  @override
  Future<String?> notes(String bookmarkId) async => kept[bookmarkId];

  @override
  Future<void> saveNotes(String bookmarkId, String notes) async =>
      kept[bookmarkId] = notes;

  @override
  Future<void> deleteNotes(String bookmarkId) async => kept.remove(bookmarkId);
}
