import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/src/add_bookmark_sheet.dart';
import 'package:features_bookmarks/src/bookmark_card.dart';
import 'package:features_bookmarks/src/failure_message.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/url_opener.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _maxContentWidth = 720.0;

class BookmarkListScreen extends ConsumerStatefulWidget {
  const BookmarkListScreen({super.key});

  @override
  ConsumerState<BookmarkListScreen> createState() => _BookmarkListScreenState();
}

class _BookmarkListScreenState extends ConsumerState<BookmarkListScreen> {
  /// Ids swiped away; hidden immediately so Dismissible leaves the tree
  /// before the repository stream catches up.
  final _hidden = <String>{};

  /// Bumped when a failed delete revives a card, so it gets a fresh
  /// Dismissible instead of the one already marked dismissed.
  final _revived = <String, int>{};

  void _snack(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> _open(Bookmark b) async {
    final opened = await ref
        .read(urlOpenerProvider)
        .open(Uri.parse(b.normalizedUrl));
    if (!opened && mounted) _snack("Couldn't open that link");
  }

  Future<void> _delete(Bookmark b) async {
    setState(() => _hidden.add(b.id));
    final result = await ref.read(deleteBookmarkProvider)(b.id);
    if (!mounted) return;
    final failure = result.failureOrNull;
    if (failure != null) {
      setState(() {
        _hidden.remove(b.id);
        _revived[b.id] = (_revived[b.id] ?? 0) + 1;
      });
      _snack(failureMessage(failure));
      return;
    }
    _snack(
      'Removed',
      action: SnackBarAction(label: 'Undo', onPressed: () => _undo(b)),
    );
  }

  Future<void> _undo(Bookmark b) async {
    final result = await ref.read(restoreBookmarkProvider)(b);
    if (!mounted) return;
    final failure = result.failureOrNull;
    if (failure != null) {
      _snack(failureMessage(failure));
      return;
    }
    setState(() => _hidden.remove(b.id));
  }

  Future<void> _signOut({bool force = false}) async {
    final result = await ref.read(signOutSafelyProvider)(
      uid: ref.read(currentUidProvider),
      force: force,
    );
    if (!mounted) return;
    switch (result) {
      case Err<SignOutOutcome>(:final failure):
        _snack(failureMessage(failure));
      case Ok<SignOutOutcome>(value: NeedsConfirmation(:final unsyncedCount)):
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => _SignOutDialog(count: unsyncedCount),
        );
        if (confirmed ?? false) await _signOut(force: true);
      case Ok<SignOutOutcome>():
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(bookmarksProvider);
    final limit = ref.watch(bookmarkLimitProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bookmarks'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More options',
            onSelected: (_) => _signOut(),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'sign-out',
                height: 48,
                child: Text('Sign out'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => AddBookmarkSheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          key: const ValueKey('content-column'),
          constraints: const BoxConstraints(maxWidth: _maxContentWidth),
          child: async.hasValue
              ? _buildList(
                  async.requireValue
                      .where((b) => !_hidden.contains(b.id))
                      .toList(),
                  limit: limit,
                  full: async.requireValue.length >= limit,
                )
              : async.hasError
              ? _ErrorView(onRetry: () => ref.invalidate(bookmarksProvider))
              : const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }

  Widget _buildList(
    List<Bookmark> items, {
    required int limit,
    required bool full,
  }) {
    if (items.isEmpty && !full) return const _EmptyView();
    final now = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      itemCount: items.length + (full ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return Padding(
            padding: const EdgeInsets.all(8),
            child: Center(
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: ref.read(bookmarkLimitProvider.notifier).loadMore,
                child: const Text('Load more'),
              ),
            ),
          );
        }
        final b = items[index];
        return Dismissible(
          key: ValueKey('${b.id}#${_revived[b.id] ?? 0}'),
          direction: DismissDirection.endToStart,
          onDismissed: (_) => _delete(b),
          background: const _DeleteBackground(),
          child: BookmarkCard(bookmark: b, now: now, onTap: () => _open(b)),
        );
      },
    );
  }
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.only(right: 24),
      alignment: Alignment.centerRight,
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bookmark_border,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'Nothing saved yet — share a link from any app or tap Add',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(
              "Couldn't load your bookmarks",
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignOutDialog extends StatelessWidget {
  const _SignOutDialog({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count == 1
        ? "1 saved link hasn't synced yet. Sign out anyway? "
              'It will upload next time you sign in as this account.'
        : "$count saved links haven't synced yet. Sign out anyway? "
              'They will upload next time you sign in as this account.';
    return AlertDialog(
      title: const Text('Unsynced links'),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Sign out anyway'),
        ),
      ],
    );
  }
}
