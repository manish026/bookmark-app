import 'dart:async';
import 'dart:convert';

import 'package:bookmarks_data/src/bookmark_mapper.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Guest-mode [BookmarkRepository]: all bookmarks live in one JSON string in
/// SharedPreferences, mirrored by an in-memory cache.
///
/// Semantics match the Firestore repository (createdAt preserved on upsert,
/// metadata only fills nulls, deleting a missing id succeeds). Writes are
/// serialised so concurrent calls cannot lose updates. See LOCAL_STORE.md.
final class LocalBookmarkRepository implements BookmarkRepository {
  /// Creates a repository. [preferences] defaults to the shared instance.
  LocalBookmarkRepository({
    SharedPreferences? preferences,
    this.storageKey = defaultStorageKey,
    DateTime Function()? now,
  }) : _preferences = preferences,
       _now = now ?? DateTime.now;

  /// Default SharedPreferences key for the guest store.
  static const defaultStorageKey = 'guest_bookmarks_v1';

  /// SharedPreferences key holding the JSON blob.
  final String storageKey;

  final SharedPreferences? _preferences;
  final DateTime Function() _now;
  final _changes = StreamController<void>.broadcast(sync: true);
  final _items = <String, Bookmark>{};
  Future<void> _tail = Future.value();

  Future<SharedPreferences> get _prefs async =>
      _preferences ?? SharedPreferences.getInstance();

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Re-reads the persisted blob into the cache. Called inside every
  /// serialised operation so another instance or browser tab that wrote in
  /// the meantime is never overwritten with a stale copy.
  Future<void> _refresh() async {
    final prefs = await _prefs;
    await prefs.reload();
    final raw = prefs.getString(storageKey);
    _items.clear();
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List<Object?>) {
          for (final e in decoded) {
            final b = e is Map<String, Object?> ? _decode(e) : null;
            if (b != null) _items[b.id] = b;
          }
        }
      } on FormatException {
        // Corrupt blob: start empty; the next write replaces it.
      }
    }
  }

  Bookmark? _decode(Map<String, Object?> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    DateTime? time(Object? v) => v is String ? DateTime.tryParse(v) : null;
    return BookmarkMapper.fromMap(id, {
      ...json,
      'createdAt': time(json['createdAt']),
      'updatedAt': time(json['updatedAt']),
    }, fallbackNow: _now());
  }

  Map<String, Object?> _encode(Bookmark b) {
    final map = BookmarkMapper.toMap(b);
    return {
      'id': b.id,
      ...map,
      'createdAt': b.createdAt.toUtc().toIso8601String(),
      'updatedAt': b.updatedAt.toUtc().toIso8601String(),
    };
  }

  List<Bookmark> _sorted() => _items.values.toList()
    ..sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

  /// Applies [change] to a copy of the freshly re-read store (so deletes and
  /// upserts from other tabs are respected) and persists it; the cache and
  /// listeners only change once the write succeeded.
  Future<Result<T>> _mutate<T>(
    Result<T> Function(Map<String, Bookmark> items) change,
  ) => _exclusive(() async {
    try {
      await _refresh();
      final draft = Map<String, Bookmark>.of(_items);
      final result = change(draft);
      if (!result.isOk) return result;
      final ok = await (await _prefs).setString(
        storageKey,
        jsonEncode([for (final b in draft.values) _encode(b)]),
      );
      if (!ok) return const Result.err(Unknown('Local store write failed'));
      _items
        ..clear()
        ..addAll(draft);
      _changes.add(null);
      return result;
    } on Object catch (e) {
      return Result.err(Unknown('Local store error: $e'));
    }
  });

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      Stream.multi((controller) {
        final sub = _changes.stream.listen(
          (_) => controller.add(_sorted().take(limit).toList()),
        );
        controller.onCancel = sub.cancel;
        _exclusive(_refresh).then(
          (_) {
            if (!controller.isClosed) {
              controller.add(_sorted().take(limit).toList());
            }
          },
          onError: (Object e, StackTrace s) {
            if (!controller.isClosed) {
              controller.addError(Unknown('Local store error: $e'), s);
            }
          },
        );
      });

  @override
  Future<Result<BookmarkPage>> fetchPage({Object? cursor, int limit = 50}) =>
      _exclusive(() async {
        if (cursor != null && cursor is! int) {
          return const Result.err(Unknown('Invalid page cursor'));
        }
        try {
          await _refresh();
        } on Object catch (e) {
          return Result.err(Unknown('Local store error: $e'));
        }
        final all = _sorted();
        final start = ((cursor as int?) ?? 0).clamp(0, all.length);
        final end = (start + limit).clamp(start, all.length);
        return Result.ok(
          BookmarkPage(
            items: all.sublist(start, end),
            nextCursor: end < all.length ? end : null,
          ),
        );
      });

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) => _mutate((items) {
    final existing = items[bookmark.id];
    final stored = existing == null
        ? bookmark
        : existing.copyWith(updatedAt: _now());
    items[bookmark.id] = stored;
    return Result.ok(stored);
  });

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) => _mutate<void>((items) {
    final existing = items[id];
    if (existing == null)
      return const Result.err(NotFound('Bookmark not found'));
    items[id] = existing.copyWith(
      title: existing.title ?? patch.title,
      description: existing.description ?? patch.description,
      imageUrl: existing.imageUrl ?? patch.imageUrl,
      siteName: existing.siteName ?? patch.siteName,
      metadataStatus: patch.status,
      metadataAttempts: patch.attempts,
      updatedAt: _now(),
    );
    return const Result.ok(null);
  });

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

  /// Read-modify-write of one bookmark on the fresh state, bumping
  /// `updatedAt` only.
  Future<Result<void>> _set(String id, Bookmark Function(Bookmark) change) =>
      _mutate<void>((items) {
        final existing = items[id];
        if (existing == null) {
          return const Result.err(NotFound('Bookmark not found'));
        }
        items[id] = change(existing).copyWith(updatedAt: _now());
        return const Result.ok(null);
      });

  @override
  Future<Result<void>> delete(String id) => _mutate<void>((items) {
    items.remove(id);
    return const Result.ok(null);
  });

  @override
  Future<Result<void>> restore(Bookmark bookmark) => _mutate<void>((items) {
    items[bookmark.id] = bookmark;
    return const Result.ok(null);
  });

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async => const Result.ok(null);

  /// Every write is answered at once, so none is ever refused later.
  @override
  Future<Result<Set<String>>> rejectedAmong(Iterable<String> ids) async =>
      const Result.ok({});

  @override
  Future<Result<List<Bookmark>>> findNeedingMetadata({
    int maxAttempts = 3,
    int limit = 10,
  }) => _exclusive(() async {
    try {
      await _refresh();
    } on Object catch (e) {
      return Result.err(Unknown('Local store error: $e'));
    }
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
  });
}
