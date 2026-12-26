import 'dart:async';

import 'dart:ui' show ImageFilter;

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/src/add_bookmark_sheet.dart';
import 'package:features_bookmarks/src/bookmark_card.dart';
import 'package:features_bookmarks/src/browse_providers.dart';
import 'package:features_bookmarks/src/clipboard_reader.dart';
import 'package:features_bookmarks/src/failure_message.dart';
import 'package:features_bookmarks/src/lesson/lesson_screen.dart';
import 'package:features_bookmarks/src/library_header.dart';
import 'package:features_bookmarks/src/library_sections.dart';
import 'package:features_bookmarks/src/link_actions.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/sign_in_prompt_host.dart';
import 'package:features_bookmarks/src/tag_editor_sheet.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:features_bookmarks/src/topics/for_you.dart';
import 'package:features_bookmarks/src/topics/topic_providers.dart';
import 'package:features_bookmarks/src/url_opener.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _maxContentWidth = 720.0;

/// From this width the navigation moves into a rail on the left.
const railBreakpoint = 840.0;

typedef _Destination = ({
  LibrarySection section,
  String label,
  IconData icon,
  IconData selectedIcon,
});

const List<_Destination> _destinations = [
  (
    section: LibrarySection.library,
    label: 'Library',
    icon: Icons.collections_bookmark_outlined,
    selectedIcon: Icons.collections_bookmark,
  ),
  (
    section: LibrarySection.unread,
    label: 'Unread',
    icon: Icons.mark_as_unread_outlined,
    selectedIcon: Icons.mark_as_unread,
  ),
  (
    section: LibrarySection.favorites,
    label: 'Favorites',
    icon: Icons.star_border,
    selectedIcon: Icons.star,
  ),
  (
    section: LibrarySection.archive,
    label: 'Archive',
    icon: Icons.archive_outlined,
    selectedIcon: Icons.archive,
  ),
  (
    section: LibrarySection.tags,
    label: 'Tags',
    icon: Icons.label_outline,
    selectedIcon: Icons.label,
  ),
];

/// The app's home: header, section row, source chips, the cards of the
/// selected section (or the tag browser), the Add button and the bottom
/// navigation (a rail on wide screens).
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

  void _snack(Widget content, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: content, action: action));
  }

  void _message(String text) => _snack(Text(text));

  void _reportFailure(Result<void> result) {
    final failure = result.failureOrNull;
    if (failure != null && mounted) _message(failureMessage(failure));
  }

  Future<void> _open(Bookmark b) async {
    final opened = await ref
        .read(urlOpenerProvider)
        .open(Uri.parse(b.normalizedUrl));
    if (!mounted) return;
    if (!opened) {
      _message("Couldn't open that link");
      return;
    }
    // Opening a link reads it; a failure here is not worth a message.
    if (b.status == BookmarkStatus.unread) {
      await ref.read(setBookmarkStatusProvider)(b.id, BookmarkStatus.read);
    }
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
      _message(failureMessage(failure));
      return;
    }
    unawaited(ref.read(lessonsProvider)?.store.delete(b.id));
    unawaited(ref.read(topicsProvider)?.store.deleteNotes(b.id));
    final palette = BookmarkPalette.of(context);
    final title = b.title?.trim().isNotEmpty ?? false
        ? b.title!
        : Uri.tryParse(b.normalizedUrl)?.host ?? b.url;
    _snack(
      Row(
        children: [
          Icon(Icons.delete_sweep, size: 20, color: palette.snackbarIcon),
          const SizedBox(width: 10),
          const Text('Removed'),
          Flexible(
            child: Text(
              ' · $title',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sansStyle(
                14,
                color: palette.snackbarForeground.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
      action: SnackBarAction(label: 'Undo', onPressed: () => _undo(b)),
    );
  }

  Future<void> _undo(Bookmark b) async {
    final result = await ref.read(restoreBookmarkProvider)(b);
    if (!mounted) return;
    final failure = result.failureOrNull;
    if (failure != null) {
      _message(failureMessage(failure));
      return;
    }
    setState(() => _hidden.remove(b.id));
  }

  Future<void> _onCardAction(Bookmark b, CardAction action) async {
    switch (action) {
      case CardAction.open:
        await _open(b);
      case CardAction.editTags:
        await TagEditorSheet.show(context, b);
      case CardAction.learn:
        await LessonScreen.show(context, b);
      case CardAction.copyLink:
        await ref.read(clipboardWriterProvider).writeText(b.normalizedUrl);
        if (mounted) _message('Link copied');
      case CardAction.toggleFavorite:
        _reportFailure(
          await ref.read(setFavoriteProvider)(b.id, !b.isFavorite),
        );
      case CardAction.toggleArchive:
        _reportFailure(
          await ref.read(setBookmarkStatusProvider)(
            b.id,
            b.status == BookmarkStatus.archived
                ? BookmarkStatus.unread
                : BookmarkStatus.archived,
          ),
        );
      case CardAction.share:
        final box = context.findRenderObject() as RenderBox?;
        await ref
            .read(linkSharerProvider)
            .share(
              Uri.parse(b.normalizedUrl),
              subject: b.title,
              origin: box == null
                  ? null
                  : box.localToGlobal(Offset.zero) & box.size,
            );
      case CardAction.delete:
        await _delete(b);
    }
  }

  Future<void> _onMenu(HeaderMenuAction action) async {
    switch (action) {
      case HeaderMenuAction.signIn:
        await ref.read(requestSignInProvider)(context);
      case HeaderMenuAction.signOut:
        await _signOut();
      case HeaderMenuAction.newestFirst:
        ref.read(sortOrderProvider.notifier).set(SortOrder.newestFirst);
      case HeaderMenuAction.oldestFirst:
        ref.read(sortOrderProvider.notifier).set(SortOrder.oldestFirst);
    }
  }

  Future<void> _signOut({bool force = false}) async {
    final result = await ref.read(signOutSafelyProvider)(
      uid: ref.read(currentUidProvider),
      force: force,
    );
    if (!mounted) return;
    switch (result) {
      case Err<SignOutOutcome>(:final failure):
        _message(failureMessage(failure));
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

  void _select(LibrarySection section) {
    ref.read(selectedViewProvider.notifier).select(section);
  }

  @override
  Widget build(BuildContext context) {
    final section = ref.watch(selectedViewProvider);
    final searching = ref.watch(searchActiveProvider);
    final wide = MediaQuery.sizeOf(context).width >= railBreakpoint;
    final index = _destinations.indexWhere((d) => d.section == section);
    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        key: const ValueKey('content-column'),
        constraints: const BoxConstraints(maxWidth: _maxContentWidth),
        child: SignInPromptHost(child: _content(section)),
      ),
    );
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && searching) closeSearch(ref.read);
      },
      child: Scaffold(
        appBar: LibraryHeader(onMenu: _onMenu),
        floatingActionButton: const _AddButton(),
        bottomNavigationBar: wide
            ? null
            : _BottomNav(selectedIndex: index, onSelected: _select),
        body: wide
            ? Row(
                children: [
                  _Rail(selectedIndex: index, onSelected: _select),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
    );
  }

  Widget _content(LibrarySection section) {
    if (section == LibrarySection.tags) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeaderRow(),
          Expanded(child: TagBrowser()),
        ],
      );
    }
    final raw = ref.watch(bookmarksProvider);
    final visible = ref.watch(visibleBookmarksProvider);
    if (visible.hasValue) {
      final limit = ref.watch(bookmarkLimitProvider);
      return _list(
        raw.requireValue.where((b) => !_hidden.contains(b.id)).toList(),
        visible.requireValue.where((b) => !_hidden.contains(b.id)).toList(),
        full: raw.requireValue.length >= limit,
      );
    }
    if (visible.hasError) {
      return _ErrorView(onRetry: () => ref.invalidate(bookmarksProvider));
    }
    return const Center(child: CircularProgressIndicator());
  }

  Widget _list(List<Bookmark> all, List<Bookmark> items, {required bool full}) {
    final section = ref.watch(selectedViewProvider);
    final filtered = ref.watch(hasActiveFiltersProvider);
    final tag = ref.watch(tagFilterProvider);
    if (section == LibrarySection.library &&
        all.isEmpty &&
        !full &&
        !filtered) {
      return const _FirstRunGuide();
    }
    final now = DateTime.now();
    return CustomScrollView(
      slivers: [
        if (section == LibrarySection.library && !filtered)
          const SliverToBoxAdapter(child: ForYou()),
        const SliverToBoxAdapter(child: SectionHeaderRow()),
        const SliverToBoxAdapter(child: SourceFilterChips()),
        if (tag != null && tag.trim().isNotEmpty)
          SliverToBoxAdapter(child: TagFilterRow(tag: tag)),
        const SliverToBoxAdapter(child: SizedBox(height: 6)),
        if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 96),
              child: _emptyFor(section, filtered: filtered),
            ),
          )
        else
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final b = items[index];
              return Dismissible(
                key: ValueKey('${b.id}#${_revived[b.id] ?? 0}'),
                direction: DismissDirection.endToStart,
                onDismissed: (_) => _delete(b),
                background: const _DeleteBackground(),
                child: BookmarkCard(
                  bookmark: b,
                  now: now,
                  accentSubtitle: index == 0,
                  canLearn: ref.watch(lessonsProvider) != null,
                  onTap: () => _open(b),
                  onAction: (action) => _onCardAction(b, action),
                ),
              );
            },
          ),
        if (full)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Center(
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: ref.read(bookmarkLimitProvider.notifier).loadMore,
                  child: const Text('Load more'),
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 96)),
      ],
    );
  }

  Widget _emptyFor(LibrarySection section, {required bool filtered}) {
    if (filtered) {
      return EmptyMessage(
        icon: Icons.search_off,
        title: 'No links match',
        message: 'Try another search or filter.',
        action: OutlinedButton(
          onPressed: () => clearFilters(ref.read),
          child: const Text('Clear filters'),
        ),
      );
    }
    return switch (section) {
      LibrarySection.unread => const EmptyMessage(
        icon: Icons.done_all,
        title: "You're all caught up",
        message: 'Links you have not opened yet show up here.',
      ),
      LibrarySection.favorites => const EmptyMessage(
        icon: Icons.star_border,
        title: 'No favorites yet',
        message: 'Tap the star on a link to keep it here',
      ),
      LibrarySection.archive => const EmptyMessage(
        icon: Icons.archive_outlined,
        title: 'Nothing archived yet',
        message: 'Archived links live here',
      ),
      LibrarySection.library || LibrarySection.tags => const EmptyMessage(
        icon: Icons.inbox_outlined,
        title: 'Your inbox is empty',
        message: 'Everything you saved is in the archive.',
      ),
    };
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton();

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: palette.fabShadow,
      ),
      child: FloatingActionButton.extended(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        backgroundColor: palette.fabBackground,
        foregroundColor: palette.fabForeground,
        shape: const StadiumBorder(),
        onPressed: () => AddBookmarkSheet.show(context),
        icon: const Icon(Icons.add),
        label: Text(
          'Add',
          style: sansStyle(
            15,
            weight: FontWeight.w700,
            color: palette.fabForeground,
          ),
        ),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.selectedIndex, required this.onSelected});

  final int selectedIndex;
  final ValueChanged<LibrarySection> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = BookmarkPalette.of(context);
    Color color(Set<WidgetState> s) => s.contains(WidgetState.selected)
        ? palette.navSelected
        : palette.navUnselected;
    // The design's indicator is a 48x28 pill (or none), smaller than the
    // bar's own 64x32 one, so the selected icon draws it.
    Widget selectedIcon(IconData icon) => Container(
      width: 48,
      height: 28,
      decoration: BoxDecoration(
        color: palette.navIndicator,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Icon(icon),
    );
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: palette.navBorder.a == 0
                ? null
                : Border(top: BorderSide(color: palette.navBorder)),
          ),
          child: NavigationBarTheme(
            data: theme.navigationBarTheme.copyWith(
              backgroundColor: palette.navBackground,
              indicatorColor: Colors.transparent,
              labelTextStyle: WidgetStateProperty.resolveWith(
                (s) => sansStyle(
                  11,
                  weight: s.contains(WidgetState.selected)
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: color(s),
                ),
              ),
              iconTheme: WidgetStateProperty.resolveWith(
                (s) => IconThemeData(size: 24, color: color(s)),
              ),
            ),
            child: NavigationBar(
              height: 64,
              elevation: 0,
              selectedIndex: selectedIndex,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              onDestinationSelected: (i) =>
                  onSelected(_destinations[i].section),
              destinations: [
                for (final d in _destinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: selectedIcon(d.selectedIcon),
                    label: d.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.selectedIndex, required this.onSelected});

  final int selectedIndex;
  final ValueChanged<LibrarySection> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = BookmarkPalette.of(context);
    return NavigationRail(
      selectedIndex: selectedIndex,
      onDestinationSelected: (i) => onSelected(_destinations[i].section),
      labelType: NavigationRailLabelType.all,
      backgroundColor: scheme.surface,
      indicatorColor: palette.navIndicator,
      groupAlignment: -0.9,
      selectedIconTheme: IconThemeData(color: palette.navSelected),
      unselectedIconTheme: IconThemeData(color: palette.navUnselected),
      selectedLabelTextStyle: sansStyle(
        12,
        weight: FontWeight.w700,
        color: palette.navSelected,
      ),
      unselectedLabelTextStyle: sansStyle(
        12,
        weight: FontWeight.w500,
        color: palette.navUnselected,
      ),
      destinations: [
        for (final d in _destinations)
          NavigationRailDestination(
            icon: Icon(d.icon),
            selectedIcon: Icon(d.selectedIcon),
            label: Text(d.label),
          ),
      ],
    );
  }
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.only(right: 24),
      decoration: BoxDecoration(
        color: palette.deleteTrack,
        borderRadius: BorderRadius.circular(16),
        border: palette.deleteTrackBorder.a == 0
            ? null
            : Border.all(color: palette.deleteTrackBorder),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            'Delete',
            style: sansStyle(
              14,
              weight: FontWeight.w600,
              color: palette.deleteTrackForeground,
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.delete, size: 26, color: palette.deleteTrackForeground),
        ],
      ),
    );
  }
}

/// The library before anything was saved: how to save from other apps,
/// and a button that pastes a link from the clipboard.
class _FirstRunGuide extends ConsumerWidget {
  const _FirstRunGuide();

  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    final text = httpUrlOrNull(
      await ref.read(clipboardReaderProvider).readText(),
    );
    if (!context.mounted) return;
    await AddBookmarkSheet.show(context, initialText: text);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = BookmarkPalette.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 96),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: palette.fabBackground,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.bookmark_add_outlined,
                size: 38,
                color: palette.fabForeground,
              ),
            ),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text(
                'Save links from anywhere',
                textAlign: TextAlign.center,
                style: headlineStyle(24, height: 32, color: palette.titleText),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Share a link to Bookmarks from any app and it lands here, '
              'ready when you are.',
              textAlign: TextAlign.center,
              style: sansStyle(15, height: 22, color: palette.subtitleText),
            ),
            const SizedBox(height: 28),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
              decoration: BoxDecoration(
                color: palette.cardBackground,
                borderRadius: BorderRadius.circular(16),
                border: palette.cardBorder.a == 0
                    ? null
                    : Border.all(color: palette.cardBorder),
                boxShadow: palette.cardShadow,
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _Step(1, Icons.apps, 'Open any app')),
                  Expanded(child: _Step(2, Icons.ios_share, 'Tap Share')),
                  Expanded(
                    child: _Step(
                      3,
                      Icons.bookmark_add_outlined,
                      'Pick Bookmarks',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => _paste(context, ref),
              icon: const Icon(Icons.content_paste),
              label: const Text('Paste a link'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.icon, this.label);

  final int number;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    return Semantics(
      label: 'Step $number: $label',
      excludeSemantics: true,
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: palette.mutedFill,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: palette.accentText),
          ),
          const SizedBox(height: 8),
          Text(
            '$number',
            style: sansStyle(
              12,
              weight: FontWeight.w700,
              color: palette.accentText,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: sansStyle(13, height: 18, color: palette.titleText),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => EmptyMessage(
    icon: Icons.error_outline,
    title: "Couldn't load your bookmarks",
    action: FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: onRetry,
      child: const Text('Retry'),
    ),
  );
}

const _syncedNote =
    'Your synced links stay in your account. Sign in again to see them.';

class _SignOutDialog extends StatelessWidget {
  const _SignOutDialog({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    // Changes are saved or deleted links the server has not received.
    // 0 means some may be unsynced but their number is unknown.
    final warning = switch (count) {
      0 =>
        'Some changes may not have synced yet. Sign out anyway? '
            'They will sync next time you sign in as this account.',
      1 =>
        "1 change hasn't synced yet. Sign out anyway? "
            'It will sync next time you sign in as this account.',
      _ =>
        "$count changes haven't synced yet. Sign out anyway? "
            'They will sync next time you sign in as this account.',
    };
    final text = '$warning $_syncedNote';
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
