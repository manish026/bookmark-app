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

/// Section title, unread badge and (for lists) the sort toggle.
class SectionHeaderRow extends ConsumerWidget {
  const SectionHeaderRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final palette = BookmarkPalette.of(context);
    final section = ref.watch(selectedViewProvider);
    final unread = ref.watch(unreadCountProvider);
    final sort = ref.watch(sortOrderProvider);
    final sortLabel = sort == SortOrder.newestFirst
        ? 'Newest first'
        : 'Oldest first';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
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
                style: serifStyle(
                  20,
                  height: 26,
                  weight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            key: const ValueKey('unread-badge'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Text(
              '$unread unread',
              style: sansStyle(
                12,
                height: 16,
                weight: FontWeight.w500,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const Spacer(),
          if (section != LibrarySection.tags)
            Semantics(
              label: 'Sort order',
              child: OutlinedButton.icon(
                key: const ValueKey('sort-toggle'),
                onPressed: ref.read(sortOrderProvider.notifier).toggle,
                style: OutlinedButton.styleFrom(
                  backgroundColor: palette.mutedFill,
                  side: BorderSide(color: palette.cardBorder),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: Icon(Icons.swap_vert, size: 18, color: scheme.primary),
                label: Text(
                  sortLabel,
                  style: serifStyle(
                    14,
                    italic: true,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Filter-chip icon colours of the light design; dark uses the palette.
const _lightFilterIcon = {
  BookmarkSource.youtube: Color(0xFFBA1A1A),
  BookmarkSource.reddit: Color(0xFF495845),
  BookmarkSource.substack: Color(0xFF814323),
  BookmarkSource.web: Color(0xFF61705C),
  BookmarkSource.x: Color(0xFF211A18),
  BookmarkSource.instagram: Color(0xFFA8325A),
};

/// 'All' plus one chip per source present among the non-archived links.
class SourceFilterChips extends ConsumerWidget {
  const SourceFilterChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(sourceFilterProvider);
    final present = ref.watch(sourcesPresentProvider);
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
            icon: Icons.check,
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
              iconColor: Theme.of(context).brightness == Brightness.dark
                  ? BookmarkPalette.of(context).sourceChip(s).iconColor
                  : _lightFilterIcon[s],
              onTap: () => notifier.toggle(s),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.iconColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color? iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = BookmarkPalette.of(context);
    final showIcon = selected || label != 'All';
    return FilterChip(
      key: ValueKey('filter-chip:$label'),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      backgroundColor: palette.mutedFill,
      selectedColor: scheme.primary,
      side: BorderSide(color: selected ? scheme.primary : palette.cardBorder),
      shape: const StadiumBorder(),
      labelPadding: const EdgeInsets.only(left: 2, right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      avatar: showIcon
          ? Icon(
              selected ? Icons.check : icon,
              size: 15,
              color: selected ? scheme.onPrimary : iconColor,
            )
          : null,
      label: Text(
        label,
        style: sansStyle(
          13,
          weight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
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
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: InputChip(
          key: const ValueKey('tag-filter-chip'),
          avatar: Icon(Icons.label, size: 16, color: scheme.onPrimaryContainer),
          label: Text(
            'tag: $tag',
            style: sansStyle(
              13,
              weight: FontWeight.w600,
              color: scheme.onPrimaryContainer,
            ),
          ),
          backgroundColor: scheme.primaryContainer,
          side: BorderSide(color: scheme.outlineVariant),
          deleteIconColor: scheme.onPrimaryContainer,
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
    final scheme = Theme.of(context).colorScheme;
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
              backgroundColor: palette.mutedFill,
              side: BorderSide(color: palette.cardBorder),
              shape: const StadiumBorder(),
              avatar: Icon(Icons.tag, size: 16, color: scheme.primary),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.tag,
                    style: serifStyle(
                      15,
                      weight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${t.count}',
                      style: sansStyle(
                        11,
                        weight: FontWeight.w600,
                        color: scheme.onPrimaryContainer,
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

/// Centred icon, serif heading, a short sentence and an optional action.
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
    final scheme = Theme.of(context).colorScheme;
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
              child: Icon(icon, size: 30, color: scheme.primary),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: serifStyle(
                  20,
                  height: 26,
                  weight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: serifStyle(
                  15,
                  height: 21,
                  italic: true,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action],
          ],
        ),
      ),
    );
  }
}
