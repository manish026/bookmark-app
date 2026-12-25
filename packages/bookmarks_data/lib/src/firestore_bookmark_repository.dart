import 'dart:async';

import 'package:bookmarks_data/src/bookmark_mapper.dart';
import 'package:bookmarks_data/src/firestore_failure.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:core/core.dart';

/// [BookmarkRepository] over `users/{uid}/bookmarks` in Cloud Firestore.
///
/// Writes are local-first: Firestore applies them to its local cache at once
/// and syncs later, so a write future may stay pending while offline. Writes
/// therefore wait at most [localWriteGrace] for a server verdict (to surface
/// quick rejections such as permission-denied) and otherwise report success.
/// Saves read the local cache only, never the server, so a share never
/// blocks on the network (anti-goal 4). Nothing here throws; every error
/// becomes a [Failure].
///
/// Deletes the server has not confirmed are recorded in [PendingDeletesStore]
/// (when given), because clearing the cache on sign-out would drop them and
/// the bookmark would return from the server; [replayPendingDeletes] issues
/// them again at that account's next sign-in.
final class FirestoreBookmarkRepository
    implements BookmarkRepository, UnsyncedSaves {
  /// Creates a repository for [uid].
  FirestoreBookmarkRepository(
    this._firestore,
    this.uid, {
    DateTime Function()? now,
    this.localWriteGrace = const Duration(seconds: 2),
    PendingDeletesStore? pendingDeletes,
  }) : _now = now ?? DateTime.now,
       _pendingDeletes = pendingDeletes;

  final FirebaseFirestore _firestore;
  final DateTime Function() _now;
  final PendingDeletesStore? _pendingDeletes;

  /// The signed-in user this repository is bound to.
  final String uid;

  /// How long a write waits for the server before being treated as queued.
  final Duration localWriteGrace;

  /// Writes not yet answered by the server, settling to their error or null.
  final _inFlight = <Future<Object?>>{};

  /// Rejections of writes that had already been reported as queued, not
  /// yet reported by [waitForPendingWrites] (each is reported once).
  final _unreported = <Failure>[];

  /// The same rejections by document id, for [rejectedAmong]. An entry
  /// stays until a new write for that id is issued, so a caller can check
  /// its own ids even after another caller's wait consumed the report.
  final _rejectedIds = <String, Failure>{};

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection('users/$uid/bookmarks');

  Bookmark? _parse(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (data == null) return null;
    return BookmarkMapper.fromMap(doc.id, data, fallbackNow: _now());
  }

  List<Bookmark> _parseAll(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) => [for (final d in docs) ?_parse(d)];

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) {
    try {
      return _col
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((s) => _parseAll(s.docs))
          .handleError((Object e, StackTrace s) => throw mapFirestoreError(e));
    } on Object catch (e) {
      return Stream.error(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<BookmarkPage>> fetchPage({
    Object? cursor,
    int limit = 50,
  }) async {
    try {
      var query = _col.orderBy('createdAt', descending: true);
      if (cursor != null) {
        if (cursor is! DocumentSnapshot) {
          return const Result.err(Unknown('Invalid page cursor'));
        }
        query = query.startAfterDocument(cursor);
      }
      final snap = await query.limit(limit).get();
      return Result.ok(
        BookmarkPage(
          items: _parseAll(snap.docs),
          nextCursor: snap.docs.length >= limit ? snap.docs.last : null,
        ),
      );
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    try {
      final ref = _col.doc(bookmark.id);
      // The cache only: a save never waits on the server.
      final cached = await _cachedDoc(ref);
      final stored = cached == null ? null : _parse(cached);
      if (stored != null) return Result.ok(await _touch(ref, stored));
      try {
        // A merge never removes fields the stored document may already have.
        await _write(
          bookmark.id,
          ref.set(BookmarkMapper.toMap(bookmark), SetOptions(merge: true)),
        );
      } on FirebaseException catch (e) {
        // Not cached here, but the server already has it: the rules refuse
        // the write because it would change `createdAt`, so the stored
        // document is intact. The quick verdict means we are online.
        if (e.code != 'permission-denied') rethrow;
        final server = await ref.get();
        final existing = server.exists ? _parse(server) : null;
        if (existing == null) rethrow;
        return Result.ok(await _touch(ref, existing));
      }
      return Result.ok(bookmark);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  /// Bumps `updatedAt` of an existing document and returns it.
  Future<Bookmark> _touch(
    DocumentReference<Map<String, dynamic>> ref,
    Bookmark stored,
  ) async {
    final updated = stored.copyWith(updatedAt: _now());
    await _write(
      stored.id,
      ref.update({'updatedAt': Timestamp.fromDate(updated.updatedAt)}),
    );
    return updated;
  }

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) async {
    try {
      final ref = _col.doc(id);
      // Enrichment targets documents written on this device, so they are
      // normally cached; only an uncached one needs the server.
      final doc = await _cachedDoc(ref) ?? await _getDoc(ref);
      final data = doc?.data();
      if (doc == null || data == null) {
        return const Result.err(NotFound('Bookmark not found'));
      }
      bool isNull(String key) => data[key] is! String;
      final update = <String, Object?>{
        if (patch.title != null && isNull('title')) 'title': patch.title,
        if (patch.description != null && isNull('description'))
          'description': patch.description,
        if (patch.imageUrl != null && isNull('imageUrl'))
          'imageUrl': patch.imageUrl,
        if (patch.siteName != null && isNull('siteName'))
          'siteName': patch.siteName,
        'metadataStatus': patch.status.name,
        'metadataAttempts': patch.attempts,
        'updatedAt': Timestamp.fromDate(_now()),
      };
      await _write(id, ref.update(update));
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<void>> applySummary({
    required String id,
    required SummaryPatch patch,
  }) async {
    final invalid = checkTagLimits(patch.tags);
    if (invalid != null) return Result.err(invalid);
    try {
      final ref = _col.doc(id);
      final doc = await _cachedDoc(ref) ?? await _getDoc(ref);
      final before = doc == null ? null : _parse(doc);
      if (before == null) {
        return const Result.err(NotFound('Bookmark not found'));
      }
      // Only the fields that change, so a concurrent edit is not undone.
      await _write(
        id,
        ref.update({
          if (before.summary == null && patch.summary != null)
            'summary': patch.summary,
          if (before.summaryHi == null && patch.summaryHi != null)
            'summaryHi': patch.summaryHi,
          if (before.tags.isEmpty && patch.tags.isNotEmpty)
            'tags': List<String>.of(patch.tags),
          'summaryAttempts': patch.attempts,
          'updatedAt': Timestamp.fromDate(_now()),
        }),
      );
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<void>> setFavorite(String id, bool value) =>
      _setField(id, 'isFavorite', value ? true : FieldValue.delete());

  @override
  Future<Result<void>> setStatus(String id, BookmarkStatus status) =>
      _setField(id, 'status', status.name);

  @override
  Future<Result<void>> setTags(String id, List<String> tags) async {
    final invalid = checkTagLimits(tags);
    if (invalid != null) return Result.err(invalid);
    return _setField(
      id,
      'tags',
      tags.isEmpty ? FieldValue.delete() : List<String>.of(tags),
    );
  }

  /// Updates one field plus `updatedAt` of an existing document, local
  /// first like every write ([_write]). A field-level update, so concurrent
  /// setters of different fields never undo each other. A value of
  /// `FieldValue.delete()` removes the field (false / empty are omitted).
  Future<Result<void>> _setField(String id, String field, Object value) async {
    try {
      final ref = _col.doc(id);
      // Usually cached (the list shows it); only an uncached one needs the
      // server, as in applyMetadata.
      final doc = await _cachedDoc(ref) ?? await _getDoc(ref);
      if (doc == null || doc.data() == null) {
        return const Result.err(NotFound('Bookmark not found'));
      }
      await _write(
        id,
        ref.update({field: value, 'updatedAt': Timestamp.fromDate(_now())}),
      );
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<void>> delete(String id) async {
    try {
      await _write(id, _col.doc(id).delete(), isDelete: true);
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<void>> restore(Bookmark bookmark) async {
    try {
      await _write(
        bookmark.id,
        _col.doc(bookmark.id).set(BookmarkMapper.toMap(bookmark)),
      );
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  /// Also fails once with the server's verdict if a write that outlived
  /// [localWriteGrace] was rejected since the last call: Firestore resolves
  /// its own wait for rejected writes too. Only one caller sees that report;
  /// a caller that deletes local copies afterwards (guest migration) checks
  /// its own ids with [rejectedAmong], which every caller sees.
  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    // Only the writes issued before this call, as Firestore's own wait.
    final issued = _inFlight.toList();
    final watch = Stopwatch()..start();
    try {
      await _firestore.waitForPendingWrites().timeout(timeout);
      // The server has answered those writes; let their futures settle.
      final left = timeout - watch.elapsed;
      await Future.wait(issued).timeout(left.isNegative ? Duration.zero : left);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
    if (_unreported.isEmpty) return const Result.ok(null);
    final first = _unreported.first;
    _unreported.clear();
    return Result.err(first);
  }

  @override
  Future<Result<Set<String>>> rejectedAmong(Iterable<String> ids) async =>
      Result.ok({
        for (final id in ids)
          if (_rejectedIds.containsKey(id)) id,
      });

  @override
  Future<Result<List<Bookmark>>> findNeedingMetadata({
    int maxAttempts = 3,
    int limit = 10,
  }) async {
    try {
      // Equality plus a range on another field would need a composite index,
      // so the attempts cap is applied client-side over a slightly wider page.
      final snap = await _col
          .where('metadataStatus', isEqualTo: MetadataStatus.pending.name)
          .limit(limit * 5)
          .get();
      final items = _parseAll(snap.docs)
          .where((b) => b.metadataAttempts < maxAttempts)
          .take(limit)
          .toList();
      return Result.ok(items);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<int>> countUnsynced() async {
    try {
      final deletes = await _pendingDeletes?.idsFor(uid) ?? const {};
      return Result.ok((await _unsynced()).length + deletes.length);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<int>> replayPendingDeletes() async {
    final store = _pendingDeletes;
    if (store == null) return const Result.ok(0);
    try {
      final ids = await store.idsFor(uid);
      for (final id in ids) {
        final r = await delete(id);
        if (!r.isOk) return Result.err(r.failureOrNull!);
      }
      return Result.ok(ids.length);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<int>> exportUnsyncedToQueue(
    PendingQueue queue, {
    required String uid,
  }) async {
    try {
      final unsent = await _unsynced();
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
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  /// Bookmarks with local writes the server has not received, from the
  /// local cache only.
  Future<List<Bookmark>> _unsynced() async {
    final snap = await _col.get(const GetOptions(source: Source.cache));
    return [
      for (final d in snap.docs)
        if (d.metadata.hasPendingWrites) ?_parse(d),
    ];
  }

  /// Reads a document from the server, or from the cache when the server is
  /// unreachable.
  Future<DocumentSnapshot<Map<String, dynamic>>?> _getDoc(
    DocumentReference<Map<String, dynamic>> ref,
  ) async {
    DocumentSnapshot<Map<String, dynamic>> snap;
    try {
      snap = await ref.get();
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable') rethrow;
      try {
        snap = await ref.get(const GetOptions(source: Source.cache));
      } on FirebaseException {
        return null;
      }
    }
    return snap.exists ? snap : null;
  }

  /// Reads a document from the local cache only; null if it is not cached
  /// or cached as missing.
  Future<DocumentSnapshot<Map<String, dynamic>>?> _cachedDoc(
    DocumentReference<Map<String, dynamic>> ref,
  ) async {
    try {
      final snap = await ref.get(const GetOptions(source: Source.cache));
      return snap.exists ? snap : null;
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') return null;
      rethrow;
    }
  }

  /// Awaits a write of document [id] for [localWriteGrace]; a
  /// still-pending write is queued locally and counts as success. If the
  /// server rejects it later, the rejection is reported by the next
  /// [waitForPendingWrites] and kept for [rejectedAmong].
  ///
  /// A delete ([isDelete]) is recorded as unconfirmed until the server
  /// answers it; any other write of [id] cancels a recorded delete, so a
  /// replay can never remove a bookmark that was restored or saved again.
  Future<void> _write(
    String id,
    Future<void> write, {
    bool isDelete = false,
  }) async {
    // Catch the outcome before any await, so a write that fails at once is
    // never an uncaught error.
    final outcome = write.then<Object?>((_) => null, onError: (Object e) => e);
    final deletes = _pendingDeletes;
    if (deletes != null) {
      await (isDelete ? deletes.add(uid, id) : deletes.remove(uid, id));
    }
    _rejectedIds.remove(id);
    var queued = false;
    final settled = outcome.then((error) async {
      // Answered (accepted or refused): nothing left to replay. Errors
      // without a verdict (the cache was cleared) keep the record.
      final failure = error == null ? null : mapFirestoreError(error);
      final answered =
          failure == null ||
          failure is PermissionDenied ||
          failure is InvalidUrl;
      if (isDelete && deletes != null && answered) {
        await deletes.remove(uid, id);
      }
      return error;
    });
    _inFlight.add(settled);
    unawaited(
      settled.then((error) {
        _inFlight.remove(settled);
        if (error != null && queued) {
          final failure = mapFirestoreError(error);
          _unreported.add(failure);
          _rejectedIds[id] = failure;
        }
      }),
    );
    final error = await settled.timeout(
      localWriteGrace,
      onTimeout: () {
        queued = true;
        return null;
      },
    );
    if (error != null) throw error;
  }
}
