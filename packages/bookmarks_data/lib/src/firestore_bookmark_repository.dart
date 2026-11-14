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
/// Nothing here throws; every error becomes a [Failure].
final class FirestoreBookmarkRepository implements BookmarkRepository {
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
      final existing = await _getDoc(ref);
      if (existing != null) {
        final stored = _parse(existing);
        if (stored != null) {
          final updated = stored.copyWith(updatedAt: _now());
          await _write(
            ref.update({'updatedAt': Timestamp.fromDate(updated.updatedAt)}),
          );
          return Result.ok(updated);
        }
      }
      await _write(ref.set(BookmarkMapper.toMap(bookmark)));
      return Result.ok(bookmark);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
  }

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) async {
    try {
      final ref = _col.doc(id);
      final doc = await _getDoc(ref);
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

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      await _firestore.waitForPendingWrites().timeout(timeout);
      return const Result.ok(null);
    } on Object catch (e) {
      return Result.err(mapFirestoreError(e));
    }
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

  /// Reads a document, serving from cache when the server is unreachable.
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

  /// Awaits a write for [localWriteGrace]; a still-pending write is queued
  /// locally and counts as success, but its late error is swallowed.
  Future<void> _write(Future<void> write) async {
    unawaited(write.then<void>((_) {}, onError: (Object _) {}));
    await write.timeout(localWriteGrace, onTimeout: () {});
  }
}
