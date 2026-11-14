import 'dart:ui' show ImageFilter;

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/browse_providers.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Height of the header bar, without the status bar.
const libraryHeaderHeight = 64.0;

/// Entries of the overflow and avatar menus.
enum HeaderMenuAction {
  /// Guest: offer sign-in to sync.
  signIn,

  /// Signed in: the safe sign-out flow.
  signOut,

  /// Sort newest first.
  newestFirst,

  /// Sort oldest first.
  oldestFirst,
}

/// The fixed top bar: brand, search, overflow menu and avatar; or, while
/// searching, a search field with back and clear buttons.
class LibraryHeader extends ConsumerWidget implements PreferredSizeWidget {
  const LibraryHeader({required this.onMenu, super.key});

  /// Handles both menus.
  final ValueChanged<HeaderMenuAction> onMenu;

  @override
  Size get preferredSize => const Size.fromHeight(libraryHeaderHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final palette = BookmarkPalette.of(context);
    final searching = ref.watch(searchActiveProvider);
    final dark = scheme.brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: DecoratedBox(
        decoration: BoxDecoration(boxShadow: palette.headerShadow),
        // Translucent and blurred, as in the design.
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Material(
              color: palette.headerBackground,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: palette.headerBorder.a == 0
                      ? null
                      : Border(bottom: BorderSide(color: palette.headerBorder)),
                ),
                child: SafeArea(
                  bottom: false,
                  child: SizedBox(
                    height: libraryHeaderHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: searching
                          ? const _SearchBar()
                          : _BrandBar(onMenu: onMenu),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandBar extends ConsumerWidget {
  const _BrandBar({required this.onMenu});

  final ValueChanged<HeaderMenuAction> onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = BookmarkPalette.of(context);
    final signedIn = ref.watch(isSignedInProvider);
    final sort = ref.watch(sortOrderProvider);
    final brand = headlineStyle(20, height: 28, color: palette.brandText);
    // The design adds the section path only from small-tablet widths.
    final wide = MediaQuery.sizeOf(context).width >= 640;
    return Row(
      children: [
        const SizedBox(width: 8),
        ExcludeSemantics(
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: palette.avatarBackground,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_stories,
              size: 18,
              color: palette.avatarForeground,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Bookmarks',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: brand,
                  ),
                ),
              ),
              if (wide)
                Text(
                  ' / Library',
                  maxLines: 1,
                  style: brand.copyWith(
                    fontWeight: FontWeight.w400,
                    fontVariations: const [FontVariation.weight(400)],
                    color: palette.subtitleText,
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Search',
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: Icon(Icons.search, color: palette.headerIcon),
          onPressed: () => ref.read(searchActiveProvider.notifier).set(true),
        ),
        PopupMenuButton<HeaderMenuAction>(
          tooltip: 'More options',
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: Icon(Icons.more_vert, color: palette.headerMoreIcon),
          onSelected: onMenu,
          itemBuilder: (_) => [
            if (signedIn)
              const PopupMenuItem(
                value: HeaderMenuAction.signOut,
                height: 48,
                child: Text('Sign out'),
              )
            else
              const PopupMenuItem(
                value: HeaderMenuAction.signIn,
                height: 48,
                child: Text('Sync across devices'),
              ),
            const PopupMenuDivider(),
            CheckedPopupMenuItem(
              value: HeaderMenuAction.newestFirst,
              checked: sort == SortOrder.newestFirst,
              child: const Text('Newest first'),
            ),
            CheckedPopupMenuItem(
              value: HeaderMenuAction.oldestFirst,
              checked: sort == SortOrder.oldestFirst,
              child: const Text('Oldest first'),
            ),
          ],
        ),
        _AvatarButton(onMenu: onMenu, palette: palette),
      ],
    );
  }
}

class _AvatarButton extends ConsumerWidget {
  const _AvatarButton({required this.onMenu, required this.palette});

  final ValueChanged<HeaderMenuAction> onMenu;
  final BookmarkPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(isSignedInProvider);
    final label = ref.watch(accountLabelProvider);
    final avatar = Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: palette.avatarBackground,
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.person, size: 20, color: palette.avatarForeground),
    );
    final style = IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: EdgeInsets.zero,
    );
    if (!signedIn) {
      return IconButton(
        tooltip: 'Sign in',
        style: style,
        icon: avatar,
        onPressed: () => onMenu(HeaderMenuAction.signIn),
      );
    }
    return PopupMenuButton<HeaderMenuAction>(
      tooltip: 'Account',
      style: style,
      icon: avatar,
      onSelected: onMenu,
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          height: 56,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Signed in as',
                style: sansStyle(12, color: palette.subtleText),
              ),
              Text(
                label ?? 'your account',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sansStyle(
                  15,
                  weight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: HeaderMenuAction.signOut,
          height: 48,
          child: Text('Sign out'),
        ),
      ],
    );
  }
}

class _SearchBar extends ConsumerStatefulWidget {
  const _SearchBar();

  @override
  ConsumerState<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends ConsumerState<_SearchBar> {
  late final _controller = TextEditingController(
    text: ref.read(searchQueryProvider),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _close() => closeSearch(ref.read);

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final query = ref.watch(searchQueryProvider);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Row(
        children: [
          IconButton(
            tooltip: 'Close search',
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: Icon(Icons.arrow_back, color: palette.headerMoreIcon),
            onPressed: _close,
          ),
          Expanded(
            child: TextField(
              key: const ValueKey('search-field'),
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              style: sansStyle(16, color: palette.titleText),
              onChanged: ref.read(searchQueryProvider.notifier).set,
              decoration: InputDecoration(
                hintText: 'Search your links',
                hintStyle: sansStyle(16, color: palette.subtleText),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          if (query.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: Icon(Icons.close, color: palette.headerMoreIcon),
              onPressed: () {
                _controller.clear();
                ref.read(searchQueryProvider.notifier).set('');
              },
            ),
        ],
      ),
    );
  }
}
