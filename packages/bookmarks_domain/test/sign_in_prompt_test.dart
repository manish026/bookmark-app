import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 14, 12);
  var clock = t0;
  late SignInPromptPolicy policy;

  setUp(() {
    clock = t0;
    policy = SignInPromptPolicy(now: () => clock);
  });

  test('guestUid is the reserved tag', () => expect(guestUid, '__guest__'));

  group('SignInPromptState', () {
    test('defaults', () {
      const s = SignInPromptState();
      expect(s.saveCount, 0);
      expect(s.promptsShown, 0);
      expect(s.lastPromptAt, isNull);
      expect(s.dismissedForever, isFalse);
    });

    test('copyWith replaces fields and keeps the rest', () {
      final s = const SignInPromptState().copyWith(
        saveCount: 2,
        promptsShown: 1,
        lastPromptAt: t0,
        dismissedForever: true,
      );
      expect(s.saveCount, 2);
      expect(s.promptsShown, 1);
      expect(s.lastPromptAt, t0);
      expect(s.dismissedForever, isTrue);
      expect(s.copyWith(saveCount: 5).lastPromptAt, t0);
    });

    test('equality and hashCode', () {
      final a = SignInPromptState(saveCount: 1, lastPromptAt: t0);
      final b = SignInPromptState(saveCount: 1, lastPromptAt: t0);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == const SignInPromptState(saveCount: 1), isFalse);
      expect(a == const SignInPromptState(), isFalse);
    });

    test('json round trip', () {
      final s = SignInPromptState(
        saveCount: 7,
        promptsShown: 2,
        lastPromptAt: t0,
        dismissedForever: true,
      );
      expect(SignInPromptState.fromJson(s.toJson()), s);
      const empty = SignInPromptState();
      expect(SignInPromptState.fromJson(empty.toJson()), empty);
    });

    test('fromJson tolerates missing and garbage fields', () {
      expect(SignInPromptState.fromJson(const {}), const SignInPromptState());
      final s = SignInPromptState.fromJson(const {
        'saveCount': 'many',
        'promptsShown': null,
        'lastPromptAt': 'not a date',
        'dismissedForever': 'yes',
      });
      expect(s, const SignInPromptState());
      final partial = SignInPromptState.fromJson({
        'saveCount': 4.0,
        'promptsShown': -3,
        'lastPromptAt': 12345,
        'dismissedForever': true,
      });
      expect(partial.saveCount, 4);
      expect(partial.promptsShown, 0);
      expect(partial.lastPromptAt, isNull);
      expect(partial.dismissedForever, isTrue);
    });

    test(
      'fromJson drops a negative saveCount and keeps a large promptsShown',
      () {
        final s = SignInPromptState.fromJson(const {
          'saveCount': -1,
          'promptsShown': 99,
        });
        expect(s.saveCount, 0);
        expect(s.promptsShown, 99);
      },
    );
  });

  group('shouldPrompt thresholds', () {
    const thresholds = [1, 3, 10, 25];
    for (var shown = 0; shown < 4; shown++) {
      final need = thresholds[shown];
      test('prompt #${shown + 1} needs $need saves', () {
        final old = t0.subtract(const Duration(days: 30));
        SignInPromptState at(int saves) => SignInPromptState(
          saveCount: saves,
          promptsShown: shown,
          lastPromptAt: shown == 0 ? null : old,
        );
        expect(policy.shouldPrompt(at(need - 1)), isFalse);
        expect(policy.shouldPrompt(at(need)), isTrue);
        expect(policy.shouldPrompt(at(need + 100)), isTrue);
      });
    }

    test('never after 4 prompts', () {
      final s = SignInPromptState(
        saveCount: 1000,
        promptsShown: 4,
        lastPromptAt: t0.subtract(const Duration(days: 365)),
      );
      expect(policy.shouldPrompt(s), isFalse);
    });

    test('zero saves never prompts', () {
      expect(policy.shouldPrompt(const SignInPromptState()), isFalse);
    });

    test('dismissedForever blocks everything', () {
      expect(
        policy.shouldPrompt(
          const SignInPromptState(saveCount: 50, dismissedForever: true),
        ),
        isFalse,
      );
    });
  });

  group('7 day gap', () {
    SignInPromptState shownAt(DateTime at) =>
        SignInPromptState(saveCount: 3, promptsShown: 1, lastPromptAt: at);

    test('blocked just under 7 days', () {
      final last = t0.subtract(
        const Duration(days: 7) - const Duration(seconds: 1),
      );
      expect(policy.shouldPrompt(shownAt(last)), isFalse);
    });

    test('allowed at exactly 7 days', () {
      expect(
        policy.shouldPrompt(shownAt(t0.subtract(const Duration(days: 7)))),
        isTrue,
      );
    });

    test('allowed after 7 days', () {
      expect(
        policy.shouldPrompt(shownAt(t0.subtract(const Duration(days: 8)))),
        isTrue,
      );
    });

    test('blocked when shown now', () {
      expect(policy.shouldPrompt(shownAt(t0)), isFalse);
    });

    test('uses the injected clock', () {
      final s = shownAt(t0);
      expect(policy.shouldPrompt(s), isFalse);
      clock = t0.add(const Duration(days: 7));
      expect(policy.shouldPrompt(s), isTrue);
    });
  });

  group('transitions', () {
    test('onSaveCount takes the max', () {
      const s = SignInPromptState(saveCount: 5);
      expect(policy.onSaveCount(s, 3).saveCount, 5);
      expect(policy.onSaveCount(s, 9).saveCount, 9);
      expect(policy.onSaveCount(s, 5), s);
    });

    test('onPromptShown increments and stamps now', () {
      final s = policy.onPromptShown(const SignInPromptState(saveCount: 1));
      expect(s.promptsShown, 1);
      expect(s.lastPromptAt, t0);
      expect(s.saveCount, 1);
    });

    test('onDismissed keeps state, forever sets the flag', () {
      final s = SignInPromptState(
        saveCount: 3,
        promptsShown: 1,
        lastPromptAt: t0,
      );
      expect(policy.onDismissed(s), s);
      expect(policy.onDismissed(s, forever: true).dismissedForever, isTrue);
      final forever = policy.onDismissed(s, forever: true);
      expect(policy.onDismissed(forever).dismissedForever, isTrue);
    });

    test('full journey yields exactly four prompts', () {
      var s = const SignInPromptState();
      var prompts = 0;
      for (var save = 1; save <= 40; save++) {
        s = policy.onSaveCount(s, save);
        if (policy.shouldPrompt(s)) {
          prompts++;
          s = policy.onPromptShown(s);
          s = policy.onDismissed(s);
          expect(
            [1, 3, 10, 25],
            contains(save),
            reason: 'prompted at save $save',
          );
        }
        clock = clock.add(const Duration(days: 8));
      }
      expect(prompts, 4);
    });
  });

  group('InMemoryPromptStateStore', () {
    test('loads defaults then returns what was saved', () async {
      final store = InMemoryPromptStateStore();
      expect(await store.load(), const SignInPromptState());
      const s = SignInPromptState(saveCount: 2, promptsShown: 1);
      await store.save(s);
      expect(await store.load(), s);
    });
  });
}
