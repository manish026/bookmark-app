import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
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

/// The source's icon, used by chips, filter chips and image tiles.
IconData sourceIcon(BookmarkSource source) => switch (source) {
  BookmarkSource.youtube => Icons.play_circle,
  BookmarkSource.reddit => Icons.forum,
  BookmarkSource.instagram => Icons.photo_camera,
  BookmarkSource.substack => Icons.auto_stories,
  BookmarkSource.x => Icons.alternate_email,
  BookmarkSource.web => Icons.language,
};

/// The 96px thumbnail of a card: the preview image (only when
/// [isSafeImageUrl]) with a per-source overlay, or a tinted tile with the
/// source icon when there is no usable image. Radius, fill, outline and
/// shadow come from [BookmarkPalette].
class BookmarkImage extends ConsumerWidget {
  const BookmarkImage({
    required this.source,
    this.imageUrl,
    this.size = 96,
    super.key,
  });

  final BookmarkSource source;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = BookmarkPalette.of(context);
    final tile = _SourceTile(source: source, size: size);
    final url = imageUrl;
    final hasImage = url != null && url.isNotEmpty && isSafeImageUrl(url);
    final radius = BorderRadius.circular(palette.thumbnailRadius);
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: palette.thumbnailShadow,
        ),
        child: Container(
          width: size,
          height: size,
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: palette.thumbnailBorder.a == 0
              ? null
              : BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: palette.thumbnailBorder),
                ),
          decoration: BoxDecoration(
            color: palette.thumbnailBackground,
            borderRadius: radius,
          ),
          child: hasImage
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    ref.watch(bookmarkImageBuilderProvider)(context, url, tile),
                    ...switch (source) {
                      BookmarkSource.youtube => [const _PlayOverlay()],
                      BookmarkSource.substack => [const _ReadOverlay()],
                      _ => const <Widget>[],
                    },
                  ],
                )
              : tile,
        ),
      ),
    );
  }
}

/// The tile shown without a usable image: the source icon (filled, 36px at
/// the 96px size) on the source's chip tint with a faint circle in the
/// corner.
class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.source, required this.size});

  final BookmarkSource source;
  final double size;

  @override
  Widget build(BuildContext context) {
    final chip = BookmarkPalette.of(context).sourceChip(source);
    final circle = size * 56 / 96;
    return ColoredBox(
      key: const ValueKey('source-tile'),
      color: chip.background,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            right: -circle / 4,
            bottom: -circle / 4,
            width: circle,
            height: circle,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: chip.foreground.withValues(alpha: 0.1),
              ),
            ),
          ),
          Center(
            child: Icon(
              sourceIcon(source),
              color: chip.foreground,
              size: size * 36 / 96,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayOverlay extends StatelessWidget {
  const _PlayOverlay();

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    return ColoredBox(
      key: const ValueKey('play-overlay'),
      color: palette.playScrim,
      child: Center(
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: palette.playCircle,
            shape: BoxShape.circle,
            border: palette.playCircleBorder.a == 0
                ? null
                : Border.all(color: palette.playCircleBorder),
            boxShadow: const [
              BoxShadow(color: Color(0x33000000), blurRadius: 4),
            ],
          ),
          child: Icon(Icons.play_arrow, size: 20, color: palette.playIcon),
        ),
      ),
    );
  }
}

class _ReadOverlay extends StatelessWidget {
  const _ReadOverlay();

  @override
  Widget build(BuildContext context) {
    final scrim = BookmarkPalette.of(context).readScrim;
    return DecoratedBox(
      key: const ValueKey('read-overlay'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.45, 1],
          colors: [scrim.withValues(alpha: 0), scrim],
        ),
      ),
      child: const Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: EdgeInsets.all(6),
          child: Icon(Icons.menu_book, size: 14, color: Color(0xFFFFFFFF)),
        ),
      ),
    );
  }
}
