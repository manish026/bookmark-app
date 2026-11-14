import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/sign_in_prompt_controller.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _wideBreakpoint = 600.0;

enum _PromptChoice { accept, notNow, forever }

/// Wraps the list content and offers the optional sign-in: a bottom sheet
/// on narrow widths, an inline banner above [child] on wide ones. Never
/// blocks the list and never appears while signed in.
class SignInPromptHost extends ConsumerStatefulWidget {
  const SignInPromptHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SignInPromptHost> createState() => _SignInPromptHostState();
}

class _SignInPromptHostState extends ConsumerState<SignInPromptHost> {
  bool _presented = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(bookmarksProvider, (_, next) {
      final items = next.value;
      if (items != null) {
        ref
            .read(signInPromptControllerProvider.notifier)
            .observeBookmarks(items);
      }
    }, fireImmediately: true);
  }

  Future<void> _present() async {
    final controller = ref.read(signInPromptControllerProvider.notifier);
    final forever = ref.read(signInPromptControllerProvider).canDismissForever;
    final narrow = MediaQuery.sizeOf(context).width < _wideBreakpoint;
    await controller.onShown();
    if (!narrow || !mounted) return;
    final choice = await showModalBottomSheet<_PromptChoice>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => _PromptContent(
        canDismissForever: forever,
        onChoice: (c) => Navigator.of(sheetContext).pop(c),
      ),
    );
    if (!mounted) return;
    _handle(choice ?? _PromptChoice.notNow);
  }

  void _handle(_PromptChoice choice) {
    final controller = ref.read(signInPromptControllerProvider.notifier);
    switch (choice) {
      case _PromptChoice.accept:
        controller.accept(context);
      case _PromptChoice.notNow:
        controller.dismiss();
      case _PromptChoice.forever:
        controller.dismiss(forever: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(signInPromptControllerProvider);
    final signedIn = ref.watch(isSignedInProvider);
    final show = ui.visible && !signedIn;
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    if (show && !_presented) {
      _presented = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _present();
      });
    } else if (!ui.visible) {
      _presented = false;
    }
    if (!show || !wide) return widget.child;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Card(
            key: const ValueKey('sign-in-banner'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: _PromptContent(
                canDismissForever: ui.canDismissForever,
                onChoice: _handle,
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}

class _PromptContent extends StatelessWidget {
  const _PromptContent({
    required this.canDismissForever,
    required this.onChoice,
  });

  final bool canDismissForever;
  final ValueChanged<_PromptChoice> onChoice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const minSize = Size(48, 48);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Keep your links safe and on all your devices',
              style: serifStyle(
                20,
                height: 26,
                weight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Sign in with Google to sync your bookmarks. '
            'You can keep using the app without an account.',
            style: serifStyle(
              15,
              height: 21,
              italic: true,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: minSize),
            onPressed: () => onChoice(_PromptChoice.accept),
            child: const Text('Continue with Google'),
          ),
          const SizedBox(height: 4),
          TextButton(
            style: TextButton.styleFrom(minimumSize: minSize),
            onPressed: () => onChoice(_PromptChoice.notNow),
            child: const Text('Not now'),
          ),
          if (canDismissForever)
            TextButton(
              style: TextButton.styleFrom(minimumSize: minSize),
              onPressed: () => onChoice(_PromptChoice.forever),
              child: const Text("Don't ask again"),
            ),
        ],
      ),
    );
  }
}
