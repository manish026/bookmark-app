import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the UI should do about the soft sign-in prompt.
class SignInPromptUi {
  const SignInPromptUi({
    this.visible = false,
    this.canDismissForever = false,
    this.shownThisSession = false,
  });

  /// The prompt should be on screen.
  final bool visible;

  /// This is at least the 3rd prompt, so "Don't ask again" is offered.
  final bool canDismissForever;

  /// A prompt has already been recorded as shown in this session.
  final bool shownThisSession;

  SignInPromptUi copyWith({
    bool? visible,
    bool? canDismissForever,
    bool? shownThisSession,
  }) => SignInPromptUi(
    visible: visible ?? this.visible,
    canDismissForever: canDismissForever ?? this.canDismissForever,
    shownThisSession: shownThisSession ?? this.shownThisSession,
  );
}

/// Decides when to offer the optional sign-in, persisting its counters.
class SignInPromptController extends Notifier<SignInPromptUi> {
  SignInPromptState? _persisted;
  Future<void> _queue = Future<void>.value();

  /// Minimum prompt number that also offers "Don't ask again".
  static const _foreverFromPrompt = 3;

  @override
  SignInPromptUi build() => const SignInPromptUi();

  Future<SignInPromptState> _load() async =>
      _persisted ??= await ref.read(promptStateStoreProvider).load();

  Future<void> _save(SignInPromptState next) async {
    _persisted = next;
    await ref.read(promptStateStoreProvider).save(next);
  }

  Future<void> _enqueue(Future<void> Function() task) =>
      _queue = _queue.then((_) => task());

  /// Feeds the newest-first bookmark list; updates counters and decides
  /// whether the prompt should appear.
  Future<void> observeBookmarks(List<Bookmark> items) => _enqueue(() async {
    final policy = ref.read(signInPromptPolicyProvider);
    final current = await _load();
    if (!ref.mounted) return;
    var latest = policy.onSaveCount(current, items.length);
    if (latest.saveCount != current.saveCount) await _save(latest);
    if (!ref.mounted) return;
    latest = _persisted ?? latest;
    final ready =
        items.isNotEmpty &&
        (!ref.read(enrichmentEnabledProvider) ||
            items.first.metadataStatus != MetadataStatus.pending);
    if (state.visible || state.shownThisSession) return;
    if (!ref.read(isSignedInProvider) && ready && policy.shouldPrompt(latest)) {
      state = state.copyWith(
        visible: true,
        canDismissForever: latest.promptsShown + 1 >= _foreverFromPrompt,
      );
    }
  });

  /// The prompt is on screen: record it.
  Future<void> onShown() => _enqueue(() async {
    final current = await _load();
    if (!ref.mounted) return;
    state = state.copyWith(shownThisSession: true);
    await _save(ref.read(signInPromptPolicyProvider).onPromptShown(current));
  });

  /// Opens the sign-in flow and hides the prompt.
  Future<void> accept(BuildContext context) async {
    state = state.copyWith(visible: false);
    await ref.read(requestSignInProvider)(context);
  }

  /// Hides the prompt; [forever] stops it from ever returning.
  Future<void> dismiss({bool forever = false}) => _enqueue(() async {
    final current = await _load();
    if (!ref.mounted) return;
    state = state.copyWith(visible: false);
    await _save(
      ref
          .read(signInPromptPolicyProvider)
          .onDismissed(current, forever: forever),
    );
  });
}

final signInPromptControllerProvider =
    NotifierProvider<SignInPromptController, SignInPromptUi>(
      SignInPromptController.new,
      dependencies: [
        isSignedInProvider,
        requestSignInProvider,
        promptStateStoreProvider,
        signInPromptPolicyProvider,
        enrichmentEnabledProvider,
      ],
    );
