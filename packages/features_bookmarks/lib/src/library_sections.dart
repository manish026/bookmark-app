import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/bookmark_card.dart';
import 'package:features_bookmarks/src/bookmark_image.dart';
import 'package:features_bookmarks/src/browse_providers.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Title of a section's header row.
String sectionTitle(LibrarySection section) => switch (section) {
  LibrarySection.library => 'Inbox',
  LibrarySection.unread => 'Unread',
  LibrarySection.favorites => 'Favorites',
  LibrarySection.archive => 'Archive',
  LibrarySection.tags => 'Tags',
};

/// Section title, item-count badge and (for lists) the sort toggle.
class SectionHeaderRow extends ConsumerWidget {
  const SectionHeaderRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = BookmarkPalette.of(context);
    final section = ref.watch(selectedViewProvider);
    final count = ref.watch(visibleCountProvider);
    final sort = ref.watch(sortOrderProvider);
    final sortLabel = sort == SortOrder.newestFirst ? 'Recent' : 'Oldest';
    final badge = palette.badge;
    final pill = palette.sortPill;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
      child: Row(
        children: [
          // Title and badge take the free space, so the pill sits at the end.
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    child: Text(
                      sectionTitle(section),
                      key: const ValueKey('section-title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: headlineStyle(
                        17,
                        height: 22,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  key: const ValueKey('unread-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badge.background,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: badge.border),
                  ),
                  child: Text(
                    itemCountLabel(count),
                    style: sansStyle(
                      11,
                      height: 16,
                      weight: FontWeight.w600,
                      color: badge.foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (section != LibrarySection.tags)
            Semantics(
              label: 'Sort order',
              child: OutlinedButton.icon(
                key: const ValueKey('sort-toggle'),
                onPressed: ref.read(sortOrderProvider.notifier).toggle,
                style: OutlinedButton.styleFrom(
                  backgroundColor: pill.background,
                  side: BorderSide(color: pill.border),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: Icon(Icons.swap_vert, size: 16, color: pill.iconColor),
                label: Text(
                  sortLabel,
                  style: sansStyle(
                    12,
                    height: 16,
                    weight: FontWeight.w500,
                    color: pill.foreground,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The badge text: 'N items', or '1 item'.
String itemCountLabel(int count) => count == 1 ? '1 item' : '$count items';

/// 'All' plus one chip per source present among the non-archived links.
class SourceFilterChips extends ConsumerWidget {
  const SourceFilterChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(sourceFilterProvider);
    final present = ref.watch(sourcesPresentProvider);
    final palette = BookmarkPalette.of(context);
    final sources = [
      for (final s in BookmarkSource.values)
        if (present.contains(s) || s == selected) s,
    ];
    final notifier = ref.read(sourceFilterProvider.notifier);
    return SingleChildScrollView(
      key: const ValueKey('source-chips'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _FilterChip(
            label: 'All',
            icon: null,
            selected: selected == null,
            iconColor: null,
            onTap: () => notifier.set(null),
          ),
          for (final s in sources) ...[
            const SizedBox(width: 8),
            _FilterChip(
              label: sourceLabel(s),
              icon: sourceIcon(s),
              selected: selected == s,
              iconColor: palette.filterIcon(s),
              onTap: () => notifier.toggle(s),
            ),
          ],
        ],
      ),
    );
  }
}

/// One filter chip. A source chip always has an avatar (its icon, or a
/// check mark while selected), so the chip's avatar switcher only ever
/// swaps one Icon for another. 'All' has no avatar at all: its check mark
/// is the chip's own painted checkmark. Switching an avatar between null
/// and an icon made the switcher hold two unkeyed children when 'All' was
/// re-selected within its 150 ms fade, which asserts in debug builds.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.iconColor,
    required this.onTap,
  });

  final String label;

  /// The source icon; null for 'All'.
  final IconData? icon;
  final bool selected;
  final Color? iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final style = selected ? palette.filterSelected : palette.filterUnselected;
    final icon = this.icon;
    return FilterChip(
      key: ValueKey('filter-chip:$label'),
      selected: selected,
      showCheckmark: icon == null,
      checkmarkColor: palette.filterSelected.iconColor,
      onSelected: (_) => onTap(),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      backgroundColor: palette.filterUnselected.background,
      selectedColor: palette.filterSelected.background,
      side: BorderSide(color: style.border),
      shape: const StadiumBorder(),
      labelPadding: const EdgeInsets.only(left: 2, right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      avatar: icon == null
          ? null
          : Icon(
              selected ? Icons.check : icon,
              size: 15,
              color: selected ? style.iconColor : iconColor,
            ),
      label: Text(
        label,
        style: sansStyle(
          12,
          weight: selected ? FontWeight.w600 : FontWeight.w500,
          color: style.foreground,
        ),
      ),
    );
  }
}

/// The active tag filter as a removable chip.
class TagFilterRow extends ConsumerWidget {
  const TagFilterRow({required this.tag, super.key});

  final String tag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = BookmarkPalette.of(context);
    final style = palette.filterSelected;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: InputChip(
          key: const ValueKey('tag-filter-chip'),
          avatar: Icon(Icons.label, size: 15, color: style.iconColor),
          label: Text(
            'tag: $tag',
            style: sansStyle(
              12,
              weight: FontWeight.w600,
              color: style.foreground,
            ),
          ),
          backgroundColor: style.background,
          side: BorderSide(color: style.border),
          shape: const StadiumBorder(),
          deleteIconColor: style.foreground,
          deleteButtonTooltipMessage: 'Remove tag filter',
          onDeleted: () => ref.read(tagFilterProvider.notifier).set(null),
        ),
      ),
    );
  }
}

/// Every tag with its count; tapping one filters the library by it.
class TagBrowser extends ConsumerWidget {
  const TagBrowser({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = BookmarkPalette.of(context);
    final tags = ref.watch(tagCountsProvider);
    if (tags.isEmpty) {
      return const EmptyMessage(
        icon: Icons.label_outline,
        title: 'No tags yet',
        message: 'Tags you add to links show up here',
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final t in tags)
            ActionChip(
              key: ValueKey('tag:${t.tag}'),
              tooltip: 'Show links tagged ${t.tag}',
              onPressed: () => showTag(ref.read, t.tag),
              backgroundColor: palette.filterUnselected.background,
              side: BorderSide(color: palette.filterUnselected.border),
              shape: const StadiumBorder(),
              avatar: Icon(Icons.tag, size: 16, color: palette.accentText),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.tag,
                    style: sansStyle(
                      14,
                      weight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: palette.badge.background,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: palette.badge.border),
                    ),
                    child: Text(
                      '${t.count}',
                      style: sansStyle(
                        11,
                        weight: FontWeight.w600,
                        color: palette.badge.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Centred icon, heading, a short sentence and an optional action.
class EmptyMessage extends StatelessWidget {
  const EmptyMessage({
    required this.icon,
    required this.title,
    this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final message = this.message;
    final action = this.action;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: palette.mutedFill,
                shape: BoxShape.circle,
                border: Border.all(color: palette.cardBorder),
              ),
              child: Icon(icon, size: 30, color: palette.accentText),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: headlineStyle(20, height: 26, color: palette.titleText),
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: sansStyle(14, height: 20, color: palette.subtitleText),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action],
          ],
        ),
      ),
    );
  }
}
