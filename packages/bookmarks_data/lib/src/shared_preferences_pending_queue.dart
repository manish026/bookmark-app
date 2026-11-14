import 'dart:async';
import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [PendingQueue] stored as one JSON list in SharedPreferences.
final class SharedPreferencesPendingQueue implements PendingQueue {
  /// Creates a queue. [preferences] and [inboxChannel] exist for tests.
  SharedPreferencesPendingQueue({
    SharedPreferences? preferences,
    MethodChannel inboxChannel = const MethodChannel(inboxChannelName),
  }) : _preferences = preferences,
       _channel = inboxChannel;

  /// SharedPreferences key holding the JSON list.
  static const storageKey = 'bookmarks_data.pending_queue.v1';

  /// Name of the native inbox channel (see FIRESTORE_SCHEMA.md).
  static const inboxChannelName = 'dev.bookmarkinbox.app/inbox';

  final SharedPreferences? _preferences;
  final MethodChannel _channel;

  // Serialises read-modify-write cycles so concurrent calls never lose entries.
  Future<void> _tail = Future.value();

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<SharedPreferences> get _prefs async =>
      _preferences ?? SharedPreferences.getInstance();

  Future<List<PendingShare>> _read() async {
    final raw = (await _prefs).getString(storageKey);
    if (raw == null) return [];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return [];
    }
    if (decoded is! List<Object?>) return [];
    return [
      for (final e in decoded)
        if (e is Map<String, Object?>) ?_decode(e),
    ];
  }

  Future<void> _write(List<PendingShare> entries) async {
    await (await _prefs).setString(
      storageKey,
      jsonEncode([for (final e in entries) _encode(e)]),
    );
  }

  static Map<String, Object?> _encode(PendingShare s) => {
    'url': s.url,
    'savedFrom': s.savedFrom.name,
    'queuedAt': s.queuedAt.millisecondsSinceEpoch,
    if (s.uid != null) 'uid': s.uid,
  };

  static PendingShare? _decode(Map<String, Object?> m) {
    final url = m['url'];
    if (url is! String) return null;
    final from = m['savedFrom'];
    final at = m['queuedAt'];
    final uid = m['uid'];
    return PendingShare(
      url: url,
      savedFrom: SavedFrom.values.asNameMap()[from] ?? SavedFrom.share,
      queuedAt: DateTime.fromMillisecondsSinceEpoch(
        at is num ? at.toInt() : 0,
        isUtc: true,
      ),
      uid: uid is String ? uid : null,
    );
  }

  @override
  Future<void> enqueue(PendingShare share) => _exclusive(() async {
    final entries = await _read();
    if (entries.any((e) => e.url == share.url && e.uid == share.uid)) return;
    await _write([...entries, share]);
  });

  @override
  Future<List<PendingShare>> entriesFor(String uid) => _exclusive(() async {
    final entries = await _read();
    return [
      for (final e in entries)
        if (e.uid == null || e.uid == uid) e,
    ];
  });

  @override
  Future<int> countFor(String uid) async => (await entriesFor(uid)).length;

  @override
  Future<void> remove(PendingShare share) => _exclusive(() async {
    final entries = await _read();
    final kept = entries.where((e) => e != share).toList();
    if (kept.length != entries.length) await _write(kept);
  });

  @override
  Future<void> drainNativeInbox({String? uid}) async {
    final List<Object?>? items;
    try {
      items = await _channel.invokeListMethod<Object?>('drain');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    for (final item in items ?? const <Object?>[]) {
      if (item is! Map<Object?, Object?>) continue;
      final url = item['url'];
      if (url is! String) continue;
      final at = item['queuedAt'];
      final itemUid = item['uid'];
      await enqueue(
        PendingShare(
          url: url,
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.fromMillisecondsSinceEpoch(
            at is num ? at.toInt() : DateTime.now().millisecondsSinceEpoch,
            isUtc: true,
          ),
          uid: itemUid is String ? itemUid : uid,
        ),
      );
    }
  }
}
