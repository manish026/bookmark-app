import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/bookmark_image.dart';
import 'package:material_ui/material_ui.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String relativeSavedDate(DateTime saved, DateTime now) {
  final diff = now.difference(saved);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes}m ago';
  if (diff.inDays < 1) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${saved.day} ${_months[saved.month - 1]} ${saved.year}';
}

String sourceLabel(BookmarkSource source) => switch (source) {
  BookmarkSource.youtube => 'YouTube',
  BookmarkSource.reddit => 'Reddit',
  BookmarkSource.instagram => 'Instagram',
  BookmarkSource.substack => 'Substack',
  BookmarkSource.x => 'X',
  BookmarkSource.web => 'Web',
};

class BookmarkCard extends StatelessWidget {
  const BookmarkCard({
    required this.bookmark,
    required this.onTap,
    this.now,
    super.key,
  });

  final Bookmark bookmark;
  final VoidCallback onTap;

  /// Injectable clock for relative dates; defaults to [DateTime.now].
  final DateTime? now;

  String get _title {
    final title = bookmark.title;
    if (title != null && title.trim().isNotEmpty) return title;
    final host = Uri.tryParse(bookmark.normalizedUrl)?.host ?? '';
    return host.isNotEmpty ? host : bookmark.url;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pending = bookmark.metadataStatus == MetadataStatus.pending;
    final description = bookmark.description;
    final site = bookmark.siteName ?? sourceLabel(bookmark.source);
    final date = relativeSavedDate(bookmark.createdAt, now ?? DateTime.now());
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: 'Open $_title, $site, saved $date',
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BookmarkImage(
                    source: bookmark.source,
                    imageUrl: bookmark.imageUrl,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        if (description != null && description.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                child: Text(
                                  site,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              date,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (pending)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox.square(
                                    dimension: 12,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'fetching details…',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
