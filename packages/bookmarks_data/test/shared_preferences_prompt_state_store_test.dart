import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('loads defaults when nothing is stored', () async {
    expect(
      await SharedPreferencesPromptStateStore().load(),
      const SignInPromptState(),
    );
  });

  test('round trips and persists across instances', () async {
    final s = SignInPromptState(
      saveCount: 4,
      promptsShown: 2,
      lastPromptAt: DateTime.utc(2026, 11, 14, 12),
      dismissedForever: true,
    );
    await SharedPreferencesPromptStateStore().save(s);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('signin_prompt_state_v1'), isNotNull);
    expect(await SharedPreferencesPromptStateStore().load(), s);
  });

  for (final raw in ['{oops', '[1,2]', '"str"', '{"saveCount":"x"}', '']) {
    test('corrupt value $raw loads as defaults', () async {
      SharedPreferences.setMockInitialValues({'signin_prompt_state_v1': raw});
      expect(
        await SharedPreferencesPromptStateStore().load(),
        const SignInPromptState(),
      );
    });
  }

  test('a non-string value under the key loads as defaults', () async {
    SharedPreferences.setMockInitialValues({'signin_prompt_state_v1': 5});
    expect(
      await SharedPreferencesPromptStateStore().load(),
      const SignInPromptState(),
    );
  });
}
