/// Pending-queue tag used for guest-mode (signed-out) flushes.
const guestUid = '__guest__';

/// Persisted counters behind the soft sign-in prompt (design 6.10).
final class SignInPromptState {
  /// Creates a [SignInPromptState].
  const SignInPromptState({
    this.saveCount = 0,
    this.promptsShown = 0,
    this.lastPromptAt,
    this.dismissedForever = false,
  });

  /// Parses [json]; missing or wrongly typed fields fall back to defaults.
  factory SignInPromptState.fromJson(Map<String, Object?> json) {
    int count(Object? v) => v is num && v >= 0 ? v.toInt() : 0;
    final at = json['lastPromptAt'];
    return SignInPromptState(
      saveCount: count(json['saveCount']),
      promptsShown: count(json['promptsShown']),
      lastPromptAt: at is String ? DateTime.tryParse(at)?.toUtc() : null,
      dismissedForever: json['dismissedForever'] == true,
    );
  }

  /// Highest number of saves observed.
  final int saveCount;

  /// How many prompts were shown so far.
  final int promptsShown;

  /// When the last prompt was shown.
  final DateTime? lastPromptAt;

  /// True once the owner chose to never be asked again.
  final bool dismissedForever;

  /// Copy with changes. [lastPromptAt] can be replaced but not cleared.
  SignInPromptState copyWith({
    int? saveCount,
    int? promptsShown,
    DateTime? lastPromptAt,
    bool? dismissedForever,
  }) => SignInPromptState(
    saveCount: saveCount ?? this.saveCount,
    promptsShown: promptsShown ?? this.promptsShown,
    lastPromptAt: lastPromptAt ?? this.lastPromptAt,
    dismissedForever: dismissedForever ?? this.dismissedForever,
  );

  /// JSON-encodable map; [lastPromptAt] is ISO-8601 UTC.
  Map<String, Object?> toJson() => {
    'saveCount': saveCount,
    'promptsShown': promptsShown,
    'lastPromptAt': lastPromptAt?.toUtc().toIso8601String(),
    'dismissedForever': dismissedForever,
  };

  @override
  bool operator ==(Object other) =>
      other is SignInPromptState &&
      other.saveCount == saveCount &&
      other.promptsShown == promptsShown &&
      other.lastPromptAt == lastPromptAt &&
      other.dismissedForever == dismissedForever;

  @override
  int get hashCode =>
      Object.hash(saveCount, promptsShown, lastPromptAt, dismissedForever);
}

/// Durable storage for [SignInPromptState].
abstract interface class PromptStateStore {
  /// Loads the state, or the defaults when nothing valid is stored.
  Future<SignInPromptState> load();

  /// Persists [state].
  Future<void> save(SignInPromptState state);
}

/// When to offer sign-in to a guest: after the 1st, 3rd, 10th and 25th save,
/// at most once per 7 days, at most 4 times, never after "don't ask again".
class SignInPromptPolicy {
  /// Creates the policy. [now] is injectable for tests.
  SignInPromptPolicy({DateTime Function() now = DateTime.now}) : _now = now;

  static const _thresholds = [1, 3, 10, 25];
  static const _minGap = Duration(days: 7);

  final DateTime Function() _now;

  /// True when a prompt should be shown for [s].
  bool shouldPrompt(SignInPromptState s) {
    if (s.dismissedForever || s.promptsShown >= _thresholds.length) {
      return false;
    }
    if (s.saveCount < _thresholds[s.promptsShown]) return false;
    final last = s.lastPromptAt;
    return last == null || _now().difference(last) >= _minGap;
  }

  /// Records the current total number of saves (never decreases).
  SignInPromptState onSaveCount(SignInPromptState s, int observedCount) =>
      s.copyWith(
        saveCount: observedCount > s.saveCount ? observedCount : s.saveCount,
      );

  /// Records that a prompt was just shown.
  SignInPromptState onPromptShown(SignInPromptState s) =>
      s.copyWith(promptsShown: s.promptsShown + 1, lastPromptAt: _now());

  /// Records a dismissal; [forever] stops all future prompts.
  SignInPromptState onDismissed(SignInPromptState s, {bool forever = false}) =>
      forever ? s.copyWith(dismissedForever: true) : s;
}
