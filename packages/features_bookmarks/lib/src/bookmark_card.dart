import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/bookmark_image.dart';
import 'package:features_bookmarks/src/relative_time.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:material_ui/material_ui.dart';

String sourceLabel(BookmarkSource source) => switch (source) {
  BookmarkSource.youtube => 'YouTube',
  BookmarkSource.reddit => 'Reddit',
  BookmarkSource.instagram => 'Instagram',
  BookmarkSource.substack => 'Substack',
  BookmarkSource.x => 'X',
  BookmarkSource.web => 'Web',
};

/// What a card asks its list to do.
enum CardAction {
  /// Open the link externally.
  open,

  /// Edit the tags.
  editTags,

  /// Copy the link.
  copyLink,

  /// Mark or unmark as a favourite.
  toggleFavorite,

  /// Archive, or restore from the archive to unread.
  toggleArchive,

  /// Share the link.
  share,

  /// Delete the bookmark.
  delete,
}

/// Most tag chips shown before a '+N' chip.
const maxCardTags = 3;

/// Minimum interactive size of every icon button (Material guidance).
const minTapTarget = Size(48, 48);

/// One saved link: thumbnail, source chip, title, site line, saved time,
/// tags and the favourite / archive / share actions. While the metadata is
/// being fetched it shows a pulsing placeholder instead of title and site.
class BookmarkCard extends StatelessWidget {
  const BookmarkCard({
    required this.bookmark,
    required this.onTap,
    this.onAction,
    this.now,
    this.accentSubtitle = false,
    super.key,
  });

  final Bookmark bookmark;

  /// Tapping the card body (opens the link).
  final VoidCallback onTap;

  /// Buttons and menu entries; null disables them.
  final ValueChanged<CardAction>? onAction;

  /// Injectable clock for relative dates; defaults to [DateTime.now].
  final DateTime? now;

  /// Draws the site line in the accent colour (the list's first card).
  final bool accentSubtitle;

  String get _host {
    final host = Uri.tryParse(bookmark.normalizedUrl)?.host ?? '';
    return host.isNotEmpty ? host : bookmark.url;
  }

  String get _title {
    final title = bookmark.title;
    if (title != null && title.trim().isNotEmpty) return title;
    return _host;
  }

  /// Site name, else the host; null when it would repeat the title.
  String? get _subtitle {
    final site = bookmark.siteName;
    final line = site != null && site.trim().isNotEmpty ? site : _host;
    return line == _title ? null : line;
  }

  bool get _pending => bookmark.metadataStatus == MetadataStatus.pending;

  bool get _archived => bookmark.status == BookmarkStatus.archived;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final date = relativeTime(now ?? DateTime.now(), bookmark.createdAt);
    final label = _pending
        ? 'Open $_host, ${sourceLabel(bookmark.source)}, fetching details, '
              'saved $date'
        : 'Open $_title, ${bookmark.siteName ?? sourceLabel(bookmark.source)}, '
              'saved $date';
    final body = Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: _pending
            ? _PendingBody(bookmark: bookmark, host: _host, date: date)
            : _Body(
                bookmark: bookmark,
                title: _title,
                subtitle: _subtitle,
                date: date,
                accentSubtitle: accentSubtitle,
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: palette.cardShadow,
        ),
        child: Material(
          color: palette.cardBackground,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: palette.cardBorder.a == 0
                ? BorderSide.none
                : BorderSide(color: palette.cardBorder),
          ),
          child: InkWell(
            // The body's Semantics carries the tap and its label.
            excludeFromSemantics: true,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  children: [
                    body,
                    Positioned(
                      top: 6,
                      right: 6,
                      child: _MenuButton(
                        favorite: bookmark.isFavorite,
                        archived: _archived,
                        title: _title,
                        onSelected: onAction,
                      ),
                    ),
                  ],
                ),
                if (!_pending && bookmark.summary != null)
                  _Summary(
                    key: ValueKey('summary-${bookmark.id}'),
                    en: bookmark.summary!,
                    hi: bookmark.summaryHi,
                    // YouTube does not give apps a video's subtitles.
                    label: bookmark.source == BookmarkSource.youtube
                        ? 'Summary of the description'
                        : 'Summary',
                  ),
                _ActionRow(
                  favorite: bookmark.isFavorite,
                  archived: _archived,
                  onAction: onAction,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.bookmark,
    required this.title,
    required this.subtitle,
    required this.date,
    required this.accentSubtitle,
  });

  final Bookmark bookmark;
  final String title;
  final String? subtitle;
  final String date;
  final bool accentSubtitle;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final tags = bookmark.tags;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BookmarkImage(source: bookmark.source, imageUrl: bookmark.imageUrl),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ChipRow(source: bookmark.source),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: headlineStyle(17, height: 22, color: palette.titleText),
              ),
              if (subtitle case final subtitle?) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sansStyle(
                    13,
                    height: 18,
                    color: accentSubtitle
                        ? palette.accentText
                        : palette.subtitleText,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _Meta(date: date),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in tags.take(maxCardTags)) _TagChip('#$t'),
                    if (tags.length > maxCardTags)
                      _TagChip('+${tags.length - maxCardTags}'),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The summary with a switch between English and Hindi. Starts in Hindi when
/// the device does.
class _Summary extends StatefulWidget {
  const _Summary({
    required this.en,
    required this.hi,
    required this.label,
    super.key,
  });

  final String label;
  final String en;
  final String? hi;

  @override
  State<_Summary> createState() => _SummaryState();
}

class _SummaryState extends State<_Summary> {
  bool? _picked;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final hi = widget.hi;
    final hindi =
        hi != null &&
        (_picked ?? Localizations.maybeLocaleOf(context)?.languageCode == 'hi');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 14, color: palette.accentText),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.label,
                  style: sansStyle(
                    12,
                    height: 16,
                    weight: FontWeight.w600,
                    color: palette.accentText,
                  ),
                ),
              ),
              if (hi != null)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: minTapTarget,
                    foregroundColor: palette.accentText,
                  ),
                  onPressed: () => setState(() => _picked = !hindi),
                  child: Text(hindi ? 'English' : 'हिन्दी'),
                )
              else
                SizedBox(height: minTapTarget.height),
            ],
          ),
          Text(
            hindi ? hi : widget.en,
            locale: Locale(hindi ? 'hi' : 'en'),
            style: sansStyle(14, height: 21, color: palette.titleText),
          ),
        ],
      ),
    );
  }
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.source});

  final BookmarkSource source;

  @override
  Widget build(BuildContext context) {
    final style = BookmarkPalette.of(context).sourceChip(source);
    return Padding(
      // Leaves room for the menu button drawn over the top-right corner.
      padding: const EdgeInsets.only(right: 32),
      child: SizedBox(
        height: 28,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: style.background,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: style.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(sourceIcon(source), size: 12, color: style.iconColor),
                const SizedBox(width: 4),
                Text(
                  sourceLabel(source),
                  style: sansStyle(
                    11,
                    height: 14,
                    weight: FontWeight.w600,
                    color: style.foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.date, this.host});

  final String date;
  final String? host;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final style = sansStyle(
      12,
      height: 16,
      weight: FontWeight.w500,
      color: palette.metaText,
    );
    final host = this.host;
    return Row(
      children: [
        Icon(Icons.schedule, size: 13, color: palette.metaIcon),
        const SizedBox(width: 4),
        Text(date, style: style),
        if (host != null) ...[
          Text('  ·  ', style: style),
          Flexible(
            child: Text(
              host,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: palette.mutedFill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: sansStyle(
          11,
          height: 14,
          weight: FontWeight.w500,
          color: palette.metaText,
        ),
      ),
    );
  }
}

/// The card while its metadata is fetched: a spinning sync tile, a
/// 'Fetching details…' pill with a pinging dot and pulsing skeleton bars.
/// Animations stop when the platform asks for reduced motion.
class _PendingBody extends StatefulWidget {
  const _PendingBody({
    required this.bookmark,
    required this.host,
    required this.date,
  });

  final Bookmark bookmark;
  final String host;
  final String date;

  @override
  State<_PendingBody> createState() => _PendingBodyState();
}

class _PendingBodyState extends State<_PendingBody>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final pending = palette.pendingChip;
    final pulse = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1, end: 0.55), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 0.55, end: 1), weight: 1),
    ]).animate(_controller);
    Widget bar(double widthFactor) => FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        height: 10,
        decoration: BoxDecoration(
          color: palette.mutedFillDeep,
          borderRadius: BorderRadius.circular(5),
        ),
      ),
    );
    return Row(
      key: const ValueKey('pending-card'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            color: palette.thumbnailBackground,
            borderRadius: BorderRadius.circular(palette.thumbnailRadius),
            border: Border.all(color: palette.thumbnailBorder),
          ),
          child: Center(
            child: RotationTransition(
              turns: _controller,
              child: Icon(Icons.sync, size: 26, color: palette.accentText),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ChipRow(source: widget.bookmark.source),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: pending.background,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: pending.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PingDot(animation: _controller, color: pending.iconColor),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Fetching details…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sansStyle(
                          12,
                          height: 16,
                          weight: FontWeight.w600,
                          color: pending.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              FadeTransition(
                opacity: pulse,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [bar(1), const SizedBox(height: 6), bar(0.7)],
                ),
              ),
              const SizedBox(height: 10),
              _Meta(date: widget.date, host: widget.host),
            ],
          ),
        ),
      ],
    );
  }
}

class _PingDot extends StatelessWidget {
  const _PingDot({required this.animation, required this.color});

  final Animation<double> animation;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 8,
    child: Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        AnimatedBuilder(
          animation: animation,
          builder: (_, _) => Transform.scale(
            scale: 1 + animation.value * 1.2,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.5 * (1 - animation.value)),
              ),
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
      ],
    ),
  );
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({
    required this.favorite,
    required this.archived,
    required this.title,
    required this.onSelected,
  });

  final bool favorite;
  final bool archived;
  final String title;
  final ValueChanged<CardAction>? onSelected;

  @override
  Widget build(BuildContext context) {
    final color = BookmarkPalette.of(context).subtleText;
    PopupMenuItem<CardAction> item(
      CardAction value,
      IconData icon,
      String text,
    ) => PopupMenuItem(
      value: value,
      height: 48,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Text(text),
        ],
      ),
    );
    return PopupMenuButton<CardAction>(
      tooltip: 'Link options',
      enabled: onSelected != null,
      onSelected: onSelected,
      style: IconButton.styleFrom(minimumSize: minTapTarget),
      icon: Icon(Icons.more_vert, size: 20, color: color),
      itemBuilder: (_) => [
        item(CardAction.open, Icons.open_in_new, 'Open link'),
        item(CardAction.editTags, Icons.label_outline, 'Edit tags'),
        item(CardAction.copyLink, Icons.link, 'Copy link'),
        item(
          CardAction.toggleFavorite,
          favorite ? Icons.star : Icons.star_border,
          favorite ? 'Unfavorite' : 'Favorite',
        ),
        item(
          CardAction.toggleArchive,
          archived ? Icons.unarchive_outlined : Icons.archive_outlined,
          archived ? 'Unarchive' : 'Archive',
        ),
        item(CardAction.delete, Icons.delete_outline, 'Delete'),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.favorite,
    required this.archived,
    required this.onAction,
  });

  final bool favorite;
  final bool archived;
  final ValueChanged<CardAction>? onAction;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final onAction = this.onAction;
    Widget button(
      CardAction action,
      IconData icon,
      String tooltip, {
      bool selected = false,
    }) => IconButton(
      tooltip: tooltip,
      isSelected: selected,
      style: IconButton.styleFrom(
        minimumSize: minTapTarget,
        padding: EdgeInsets.zero,
      ),
      onPressed: onAction == null ? null : () => onAction(action),
      icon: Icon(
        icon,
        size: 18,
        color: selected ? palette.favorite : palette.subtleText,
      ),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      decoration: BoxDecoration(
        border: palette.hairline.a == 0
            ? null
            : Border(top: BorderSide(color: palette.hairline)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          button(
            CardAction.toggleFavorite,
            favorite ? Icons.star : Icons.star_border,
            favorite ? 'Unfavorite' : 'Favorite',
            selected: favorite,
          ),
          if (archived)
            button(CardAction.toggleArchive, Icons.unarchive, 'Unarchive')
          else
            button(CardAction.toggleArchive, Icons.archive_outlined, 'Archive'),
          button(CardAction.share, Icons.share_outlined, 'Share'),
        ],
      ),
    );
  }
}
