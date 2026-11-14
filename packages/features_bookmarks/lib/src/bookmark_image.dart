import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef BookmarkImageBuilder = Widget Function(
  BuildContext context,
  String url,
  Widget placeholder,
);

/// Replaceable so widget tests never touch the network.
final bookmarkImageBuilderProvider = Provider<BookmarkImageBuilder>(
  (ref) =>
      (context, url, placeholder) => CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => placeholder,
      ),
);

IconData sourceIcon(BookmarkSource source) => switch (source) {
  BookmarkSource.youtube => Icons.play_circle_outline,
  BookmarkSource.reddit => Icons.forum_outlined,
  BookmarkSource.instagram => Icons.photo_camera_outlined,
  BookmarkSource.substack => Icons.article_outlined,
  BookmarkSource.x => Icons.alternate_email,
  BookmarkSource.web => Icons.public,
};

class BookmarkImage extends ConsumerWidget {
  const BookmarkImage({
    required this.source,
    this.imageUrl,
    this.size = 80,
    super.key,
  });

  final BookmarkSource source;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          sourceIcon(source),
          color: scheme.onSurfaceVariant,
          size: size / 2.5,
        ),
      ),
    );
    final url = imageUrl;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox.square(
          dimension: size,
          child: url == null || url.isEmpty
              ? placeholder
              : ref.watch(bookmarkImageBuilderProvider)(
                  context,
                  url,
                  placeholder,
                ),
        ),
      ),
    );
  }
}
