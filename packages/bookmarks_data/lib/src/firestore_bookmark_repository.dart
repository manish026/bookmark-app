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
final class FirestoreBookmarkRepository
    implements BookmarkRepository, UnsyncedSaves {
  /// Creates a repository for [uid].
  FirestoreBookmarkRepository(
    this._firestore,
    this.uid, {
    DateTime Function()? now,
    this.localWriteGrace = const Duration(seconds: 2),
  }) : _now = now ?? DateTime.now;

  final FirebaseFirestore _firestore;
  final DateTime Function() _now;

  /// The signed-in user this repository is bound to.
  final String uid;

  /// How long a write waits for the server before being treated as queued.
  final Duration localWriteGrace;

  /// Writes not yet answered by the server, settling to their error or null.
  final _inFlight = <Future<Object?>>{};

  /// Rejections of writes that had already been reported as queued.
  final _lateRejections = <Failure>[];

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
      await _write(ref.update(update));
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<void>> delete(String id) async {
    try {
      await _write(_col.doc(id).delete());
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<void>> restore(Bookmark bookmark) async {
    try {
      await _write(_col.doc(bookmark.id).set(BookmarkMapper.toMap(bookmark)));
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  /// Also fails once with the server's verdict if a write that outlived
  /// [localWriteGrace] was rejected since the last call: Firestore resolves
  /// its own wait for rejected writes too, so a caller that deletes local
  /// copies after this (guest migration) would otherwise lose refused items.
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
    if (_lateRejections.isEmpty) return const Result.ok(null);
    final first = _lateRejections.first;
    _lateRejections.clear();
    return Result.err(first);
  }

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
      return Result.ok((await _unsynced()).length);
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

  /// Awaits a write for [localWriteGrace]; a still-pending write is queued
  /// locally and counts as success. If the server rejects it later, the
  /// rejection is reported by the next [waitForPendingWrites].
  Future<void> _write(Future<void> write) async {
    var queued = false;
    final settled = write.then<Object?>((_) => null, onError: (Object e) => e);
    _inFlight.add(settled);
    unawaited(
      settled.then((error) {
        _inFlight.remove(settled);
        if (error != null && queued) {
          _lateRejections.add(mapFirestoreError(error));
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
