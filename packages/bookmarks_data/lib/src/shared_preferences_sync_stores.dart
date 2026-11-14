import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One JSON value in SharedPreferences, changed one operation at a time so
/// concurrent changes from this instance are never lost.
final class _JsonValue {
  _JsonValue(this._preferences, this.key);

  final SharedPreferences? _preferences;
  final String key;
  Future<void> _tail = Future.value();

  Future<SharedPreferences> get _prefs async =>
      _preferences ?? SharedPreferences.getInstance();

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// The stored value, or null when missing or unreadable.
  Future<Object?> read() => _exclusive(_read);

  Future<Object?> _read() async {
    final prefs = await _prefs;
    await prefs.reload();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }

  /// Replaces the stored value with `change(current)`.
  Future<void> update(Object? Function(Object? current) change) =>
      _exclusive(() async {
        final next = change(await _read());
        await (await _prefs).setString(key, jsonEncode(next));
      });
}

Set<String> _strings(Object? value) => {
  if (value is List<Object?>)
    for (final e in value)
      if (e is String) e,
};

/// [UnsyncedAccountsStore] as a JSON list of uids in SharedPreferences.
final class SharedPreferencesUnsyncedAccountsStore
    implements UnsyncedAccountsStore {
  /// Creates a store. [preferences] exists for tests.
  SharedPreferencesUnsyncedAccountsStore({SharedPreferences? preferences})
    : _value = _JsonValue(preferences, storageKey);

  /// SharedPreferences key holding the list.
  static const storageKey = 'unsynced_accounts_v1';

  final _JsonValue _value;

  @override
  Future<Set<String>> load() async => _strings(await _value.read());

  @override
  Future<void> add(String uid) =>
      _value.update((v) => [..._strings(v), uid].toSet().toList());

  @override
  Future<void> remove(String uid) =>
      _value.update((v) => (_strings(v)..remove(uid)).toList());
}

/// [PendingDeletesStore] as a JSON map of uid to ids in SharedPreferences.
final class SharedPreferencesPendingDeletesStore
    implements PendingDeletesStore {
  /// Creates a store. [preferences] exists for tests.
  SharedPreferencesPendingDeletesStore({SharedPreferences? preferences})
    : _value = _JsonValue(preferences, storageKey);

  /// SharedPreferences key holding the map.
  static const storageKey = 'pending_deletes_v1';

  final _JsonValue _value;

  static Map<String, Set<String>> _map(Object? value) => {
    if (value is Map<String, Object?>)
      for (final MapEntry(:key, :value) in value.entries) key: _strings(value),
  };

  static Map<String, List<String>> _json(Map<String, Set<String>> map) => {
    for (final MapEntry(:key, :value) in map.entries)
      if (value.isNotEmpty) key: value.toList(),
  };

  @override
  Future<Set<String>> idsFor(String uid) async =>
      _map(await _value.read())[uid] ?? {};

  @override
  Future<void> add(String uid, String id) => _value.update((v) {
    final map = _map(v);
    (map[uid] ??= {}).add(id);
    return _json(map);
  });

  @override
  Future<void> remove(String uid, String id) => _value.update((v) {
    final map = _map(v);
    map[uid]?.remove(id);
    return _json(map);
  });
}

/// [SkippedGuestLinksStore] as a JSON list of ids in SharedPreferences.
final class SharedPreferencesSkippedGuestLinksStore
    implements SkippedGuestLinksStore {
  /// Creates a store. [preferences] exists for tests.
  SharedPreferencesSkippedGuestLinksStore({SharedPreferences? preferences})
    : _value = _JsonValue(preferences, storageKey);

  /// SharedPreferences key holding the list.
  static const storageKey = 'skipped_guest_links_v1';

  final _JsonValue _value;

  @override
  Future<Set<String>> load() async => _strings(await _value.read());

  @override
  Future<void> save(Set<String> ids) => _value.update((_) => ids.toList());
}
