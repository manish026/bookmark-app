import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [PromptStateStore] keeping the state as one JSON map in SharedPreferences.
final class SharedPreferencesPromptStateStore implements PromptStateStore {
  /// Creates a store. [preferences] exists for tests.
  SharedPreferencesPromptStateStore({SharedPreferences? preferences})
    : _preferences = preferences;

  /// SharedPreferences key holding the JSON map.
  static const storageKey = 'signin_prompt_state_v1';

  final SharedPreferences? _preferences;

  Future<SharedPreferences> get _prefs async =>
      _preferences ?? SharedPreferences.getInstance();

  @override
  Future<SignInPromptState> load() async {
    try {
      final prefs = await _prefs;
      await prefs.reload();
      final raw = prefs.getString(storageKey);
      if (raw == null) return const SignInPromptState();
      final decoded = jsonDecode(raw);
      return decoded is Map<String, Object?>
          ? SignInPromptState.fromJson(decoded)
          : const SignInPromptState();
    } on Object {
      return const SignInPromptState();
    }
  }

  @override
  Future<void> save(SignInPromptState state) async {
    await (await _prefs).setString(storageKey, jsonEncode(state.toJson()));
  }
}
