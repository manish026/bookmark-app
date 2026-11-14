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

/// Whether a stored preview-image URL may be loaded: https only, and never a
/// local-network target. This is the cheap host-literal check; names that
/// merely resolve to private addresses are screened when the metadata is
/// fetched (a device cannot see DNS answers here). Any IP literal (IPv6, or
/// numeric/shorthand IPv4 such as `2130706433`) is refused, as are
/// `localhost`, `.local`, `.localhost` and `.internal` names.
bool isSafeImageUrl(String raw) {
  final Uri uri;
  try {
    uri = Uri.parse(raw.trim());
  } on FormatException {
    return false;
  }
  if (uri.scheme != 'https') return false;
  var host = uri.host.toLowerCase();
  if (host.endsWith('.')) host = host.substring(0, host.length - 1);
  if (host.isEmpty || host.contains(':')) return false;
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      host.endsWith('.internal')) {
    return false;
  }
  return !_numericHost.hasMatch(host);
}

final RegExp _numericHost = RegExp(
  r'^(0x[0-9a-f]+|\d+)(\.(0x[0-9a-f]+|\d+))*$',
  caseSensitive: false,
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
          child: url == null || url.isEmpty || !isSafeImageUrl(url)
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
