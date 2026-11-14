import 'dart:ui' show lerpDouble;

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:material_ui/material_ui.dart';

/// Colours of one chip-like element.
@immutable
class SourceChipStyle {
  /// Creates a chip style.
  const SourceChipStyle({
    required this.background,
    required this.foreground,
    required this.border,
    required this.iconColor,
  });

  /// Chip fill.
  final Color background;

  /// Label colour.
  final Color foreground;

  /// Outline colour (equal to [background] when the design has none).
  final Color border;

  /// Icon colour.
  final Color iconColor;

  /// Linear interpolation between two styles.
  static SourceChipStyle lerp(SourceChipStyle a, SourceChipStyle b, double t) =>
      SourceChipStyle(
        background: Color.lerp(a.background, b.background, t)!,
        foreground: Color.lerp(a.foreground, b.foreground, t)!,
        border: Color.lerp(a.border, b.border, t)!,
        iconColor: Color.lerp(a.iconColor, b.iconColor, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is SourceChipStyle &&
      other.background == background &&
      other.foreground == foreground &&
      other.border == border &&
      other.iconColor == iconColor;

  @override
  int get hashCode => Object.hash(background, foreground, border, iconColor);
}

/// Bookmark-specific colours of the indigo design that the Material
/// [ColorScheme] has no role for. Light values mirror the light scheme's
/// roles (the design maps every element to one); dark values follow the dark
/// mock's explicit colours. Registered as a theme extension by the app
/// theme; [of] falls back to the variant matching the brightness so widgets
/// render without it.
@immutable
class BookmarkPalette extends ThemeExtension<BookmarkPalette> {
  /// Creates a palette.
  const BookmarkPalette({
    required this.cardBackground,
    required this.cardBorder,
    required this.cardBorderHover,
    required this.cardShadow,
    required this.thumbnailRadius,
    required this.thumbnailBackground,
    required this.thumbnailBorder,
    required this.thumbnailShadow,
    required this.mutedFill,
    required this.mutedFillDeep,
    required this.hairline,
    required this.titleText,
    required this.subtitleText,
    required this.accentText,
    required this.metaText,
    required this.metaIcon,
    required this.subtleText,
    required this.favorite,
    required this.badge,
    required this.sortPill,
    required this.filterSelected,
    required this.filterUnselected,
    required this.filterIcons,
    required this.chips,
    required this.playScrim,
    required this.playCircle,
    required this.playCircleBorder,
    required this.playIcon,
    required this.readScrim,
    required this.snackbarBackground,
    required this.snackbarForeground,
    required this.snackbarAccent,
    required this.snackbarIcon,
    required this.snackbarBorder,
    required this.deleteTrack,
    required this.deleteTrackForeground,
    required this.deleteTrackBorder,
    required this.fabBackground,
    required this.fabForeground,
    required this.fabShadow,
    required this.headerBackground,
    required this.headerBorder,
    required this.headerShadow,
    required this.brandText,
    required this.headerIcon,
    required this.headerMoreIcon,
    required this.avatarBackground,
    required this.avatarForeground,
    required this.navBackground,
    required this.navBorder,
    required this.navSelected,
    required this.navUnselected,
    required this.navIndicator,
    required this.pendingChip,
  });

  /// Card fill.
  final Color cardBackground;

  /// Card outline (transparent when the design has none).
  final Color cardBorder;

  /// Card outline while hovered; also outlined buttons.
  final Color cardBorderHover;

  /// Card shadow.
  final List<BoxShadow> cardShadow;

  /// Corner radius of card thumbnails.
  final double thumbnailRadius;

  /// Thumbnail fill behind the image.
  final Color thumbnailBackground;

  /// Thumbnail outline (transparent when none).
  final Color thumbnailBorder;

  /// Thumbnail shadow.
  final List<BoxShadow> thumbnailShadow;

  /// Muted fill (search field, tag chips, placeholders).
  final Color mutedFill;

  /// Deeper muted fill (loading bars).
  final Color mutedFillDeep;

  /// Divider above the card action row (transparent when none).
  final Color hairline;

  /// Card titles.
  final Color titleText;

  /// Card site line.
  final Color subtitleText;

  /// Accent colour for the first card's site line.
  final Color accentText;

  /// Meta line text (saved time, host).
  final Color metaText;

  /// Meta line icons.
  final Color metaIcon;

  /// Tertiary text and card action icons.
  final Color subtleText;

  /// Filled favourite star.
  final Color favorite;

  /// Item-count badge of the section row (dark: #503f79 at 60% pre-blended
  /// over the surface).
  final SourceChipStyle badge;

  /// Sort pill; its icon is iconColor.
  final SourceChipStyle sortPill;

  /// Selected filter chip.
  final SourceChipStyle filterSelected;

  /// Unselected filter chip; its icon colour comes from [filterIcons].
  final SourceChipStyle filterUnselected;

  /// Source icon colours of unselected filter chips.
  final Map<BookmarkSource, Color> filterIcons;

  /// Card source chip colours per source. Translucent tokens of the dark
  /// mock (for example #93000a at 30%) are pre-blended over the #1e1f26
  /// card, so every chip colour is opaque and its contrast measurable.
  final Map<BookmarkSource, SourceChipStyle> chips;

  /// Scrim over a video thumbnail.
  final Color playScrim;

  /// Play button circle.
  final Color playCircle;

  /// Play button outline (transparent when none).
  final Color playCircleBorder;

  /// Play icon.
  final Color playIcon;

  /// Bottom gradient colour over an article thumbnail.
  final Color readScrim;

  /// Snackbar fill.
  final Color snackbarBackground;

  /// Snackbar text.
  final Color snackbarForeground;

  /// Snackbar action text.
  final Color snackbarAccent;

  /// Snackbar leading icon.
  final Color snackbarIcon;

  /// Snackbar outline (transparent when none).
  final Color snackbarBorder;

  /// Swipe-to-delete background.
  final Color deleteTrack;

  /// Swipe-to-delete icon and label.
  final Color deleteTrackForeground;

  /// Swipe-to-delete outline (transparent when none).
  final Color deleteTrackBorder;

  /// Add button fill.
  final Color fabBackground;

  /// Add button icon and label.
  final Color fabForeground;

  /// Add button shadow.
  final List<BoxShadow> fabShadow;

  /// Translucent header fill (blurred behind).
  final Color headerBackground;

  /// Header bottom border (transparent when none).
  final Color headerBorder;

  /// Header shadow.
  final List<BoxShadow> headerShadow;

  /// Brand wordmark.
  final Color brandText;

  /// Header search icon.
  final Color headerIcon;

  /// Header overflow icon.
  final Color headerMoreIcon;

  /// Account avatar fill.
  final Color avatarBackground;

  /// Account avatar icon.
  final Color avatarForeground;

  /// Translucent navigation bar fill.
  final Color navBackground;

  /// Navigation bar top border (transparent when none).
  final Color navBorder;

  /// Selected destination.
  final Color navSelected;

  /// Unselected destinations.
  final Color navUnselected;

  /// Pill behind the selected icon (transparent when none).
  final Color navIndicator;

  /// 'Fetching details…' pill of a loading card; the dot is iconColor.
  final SourceChipStyle pendingChip;

  /// Chip colours for [source].
  SourceChipStyle sourceChip(BookmarkSource source) => chips[source]!;

  /// Unselected filter-chip icon colour for [source].
  Color filterIcon(BookmarkSource source) => filterIcons[source]!;

  /// The palette of the nearest theme, or a default matching its brightness.
  static BookmarkPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<BookmarkPalette>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// Light variant.
  static const light = BookmarkPalette(
    cardBackground: Color(0xFFF5F3F7),
    cardBorder: Color(0x00F5F3F7),
    cardBorderHover: Color(0xFFC6C5D1),
    cardShadow: [
      BoxShadow(color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
    ],
    thumbnailRadius: 16,
    thumbnailBackground: Color(0xFFF0EDF1),
    thumbnailBorder: Color(0x00F0EDF1),
    thumbnailShadow: [
      BoxShadow(color: Color(0x0F1C1B1F), blurRadius: 3, offset: Offset(0, 1)),
    ],
    mutedFill: Color(0xFFF0EDF1),
    mutedFillDeep: Color(0xFFEAE7EC),
    hairline: Color(0x00C6C5D1),
    titleText: Color(0xFF1B1B1F),
    subtitleText: Color(0xFF45464F),
    accentText: Color(0xFF37437A),
    metaText: Color(0xFF45464F),
    metaIcon: Color(0xFF767680),
    subtleText: Color(0xFF45464F),
    favorite: Color(0xFF37437A),
    badge: SourceChipStyle(
      background: Color(0xFFDEDEF5),
      foreground: Color(0xFF606175),
      border: Color(0xFFDEDEF5),
      iconColor: Color(0xFF606175),
    ),
    sortPill: SourceChipStyle(
      background: Color(0xFFF5F3F7),
      foreground: Color(0xFF45464F),
      border: Color(0xFFF5F3F7),
      iconColor: Color(0xFF45464F),
    ),
    filterSelected: SourceChipStyle(
      background: Color(0xFF37437A),
      foreground: Color(0xFFFFFFFF),
      border: Color(0xFF37437A),
      iconColor: Color(0xFFFFFFFF),
    ),
    filterUnselected: SourceChipStyle(
      background: Color(0xFFF0EDF1),
      foreground: Color(0xFF45464F),
      border: Color(0xFFF0EDF1),
      iconColor: Color(0xFF45464F),
    ),
    filterIcons: {
      BookmarkSource.youtube: Color(0xFFBA1A1A),
      BookmarkSource.reddit: Color(0xFF613B4E),
      BookmarkSource.instagram: Color(0xFF5C5D71),
      BookmarkSource.substack: Color(0xFF7B5266),
      BookmarkSource.x: Color(0xFF1B1B1F),
      BookmarkSource.web: Color(0xFF37437A),
    },
    chips: {
      BookmarkSource.youtube: SourceChipStyle(
        background: Color(0xFFFFDAD6),
        foreground: Color(0xFF93000A),
        border: Color(0xFFFFDAD6),
        iconColor: Color(0xFF93000A),
      ),
      BookmarkSource.reddit: SourceChipStyle(
        background: Color(0xFFDEDEF5),
        foreground: Color(0xFF606175),
        border: Color(0xFFDEDEF5),
        iconColor: Color(0xFF606175),
      ),
      BookmarkSource.instagram: SourceChipStyle(
        background: Color(0xFFFFD8E8),
        foreground: Color(0xFF613B4E),
        border: Color(0xFFFFD8E8),
        iconColor: Color(0xFF613B4E),
      ),
      BookmarkSource.substack: SourceChipStyle(
        background: Color(0xFFEAE7EC),
        foreground: Color(0xFF45464F),
        border: Color(0xFFEAE7EC),
        iconColor: Color(0xFF45464F),
      ),
      BookmarkSource.x: SourceChipStyle(
        background: Color(0xFFE4E1E6),
        foreground: Color(0xFF1B1B1F),
        border: Color(0xFFE4E1E6),
        iconColor: Color(0xFF1B1B1F),
      ),
      BookmarkSource.web: SourceChipStyle(
        background: Color(0xFFDDE1FF),
        foreground: Color(0xFF07164C),
        border: Color(0xFFDDE1FF),
        iconColor: Color(0xFF07164C),
      ),
    },
    playScrim: Color(0x33303034),
    playCircle: Color(0xE6FFFFFF),
    playCircleBorder: Color(0x00FFFFFF),
    playIcon: Color(0xFF37437A),
    readScrim: Color(0x99303034),
    snackbarBackground: Color(0xFF303034),
    snackbarForeground: Color(0xFFF2F0F4),
    snackbarAccent: Color(0xFFB8C3FF),
    snackbarIcon: Color(0xFFECB8CF),
    snackbarBorder: Color(0x00303034),
    deleteTrack: Color(0xFFFFDAD6),
    deleteTrackForeground: Color(0xFF93000A),
    deleteTrackBorder: Color(0x00FFDAD6),
    fabBackground: Color(0xFFDDE1FF),
    fabForeground: Color(0xFF07164C),
    fabShadow: [
      BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 6)),
    ],
    headerBackground: Color(0xCCFBF8FD),
    headerBorder: Color(0x00FBF8FD),
    headerShadow: [],
    brandText: Color(0xFF1B1B1F),
    headerIcon: Color(0xFF45464F),
    headerMoreIcon: Color(0xFF45464F),
    avatarBackground: Color(0xFF37437A),
    avatarForeground: Color(0xFFFFFFFF),
    navBackground: Color(0xD9FBF8FD),
    navBorder: Color(0x00FBF8FD),
    navSelected: Color(0xFF37437A),
    navUnselected: Color(0xFF45464F),
    navIndicator: Color(0x0037437A),
    pendingChip: SourceChipStyle(
      background: Color(0xFFDDE1FF),
      foreground: Color(0xFF07164C),
      border: Color(0xFFDDE1FF),
      iconColor: Color(0xFF37437A),
    ),
  );

  /// Dark variant.
  static const dark = BookmarkPalette(
    cardBackground: Color(0xFF1E1F26),
    cardBorder: Color(0xFF2E303B),
    cardBorderHover: Color(0xFF3D404E),
    cardShadow: [
      BoxShadow(color: Color(0x59000000), blurRadius: 16, offset: Offset(0, 4)),
    ],
    thumbnailRadius: 12,
    thumbnailBackground: Color(0xFF0C0E13),
    thumbnailBorder: Color(0xFF2E303B),
    thumbnailShadow: [],
    mutedFill: Color(0xFF24262F),
    mutedFillDeep: Color(0xFF282A33),
    hairline: Color(0x992E303B),
    titleText: Color(0xFFF0F0F5),
    subtitleText: Color(0xFF9CA3AF),
    accentText: Color(0xFFBAC3FF),
    metaText: Color(0xFF90909A),
    metaIcon: Color(0xFFBAC3FF),
    subtleText: Color(0xFF90909A),
    favorite: Color(0xFFBAC3FF),
    badge: SourceChipStyle(
      background: Color(0xFF372D52),
      foreground: Color(0xFFD0BCFF),
      border: Color(0xFF503F79),
      iconColor: Color(0xFFD0BCFF),
    ),
    sortPill: SourceChipStyle(
      background: Color(0xFF1E2025),
      foreground: Color(0xFFC6C5D0),
      border: Color(0xFF2E303B),
      iconColor: Color(0xFFBAC3FF),
    ),
    filterSelected: SourceChipStyle(
      background: Color(0xFFBAC3FF),
      foreground: Color(0xFF1B2975),
      border: Color(0xFFBAC3FF),
      iconColor: Color(0xFF1B2975),
    ),
    filterUnselected: SourceChipStyle(
      background: Color(0xFF24262F),
      foreground: Color(0xFFC6C5D0),
      border: Color(0xFF2E303B),
      iconColor: Color(0xFFC6C5D0),
    ),
    filterIcons: {
      BookmarkSource.youtube: Color(0xFFFF8A80),
      BookmarkSource.reddit: Color(0xFFD0BCFF),
      BookmarkSource.instagram: Color(0xFFECB8CF),
      BookmarkSource.substack: Color(0xFFBAC3FF),
      BookmarkSource.x: Color(0xFFE2E2E9),
      BookmarkSource.web: Color(0xFFBAC3FF),
    },
    chips: {
      BookmarkSource.youtube: SourceChipStyle(
        background: Color(0xFF41161E),
        foreground: Color(0xFFFFB4AB),
        border: Color(0xFF640C15),
        iconColor: Color(0xFFFFB4AB),
      ),
      BookmarkSource.reddit: SourceChipStyle(
        background: Color(0xFF322C47),
        foreground: Color(0xFFD0BCFF),
        border: Color(0xFF413560),
        iconColor: Color(0xFFD0BCFF),
      ),
      BookmarkSource.instagram: SourceChipStyle(
        background: Color(0xFF33252E),
        foreground: Color(0xFFFFD8E8),
        border: Color(0xFF4D3644),
        iconColor: Color(0xFFECB8CF),
      ),
      BookmarkSource.substack: SourceChipStyle(
        background: Color(0xFF282A2F),
        foreground: Color(0xFFDEE0FF),
        border: Color(0xFF3B3D45),
        iconColor: Color(0xFFBAC3FF),
      ),
      BookmarkSource.x: SourceChipStyle(
        background: Color(0xFF282A2F),
        foreground: Color(0xFFE2E2E9),
        border: Color(0xFF3B3D45),
        iconColor: Color(0xFFE2E2E9),
      ),
      BookmarkSource.web: SourceChipStyle(
        background: Color(0xFF24262F),
        foreground: Color(0xFFBAC3FF),
        border: Color(0xFF3B3D4A),
        iconColor: Color(0xFFBAC3FF),
      ),
    },
    playScrim: Color(0x66000000),
    playCircle: Color(0xE6111318),
    playCircleBorder: Color(0xFF2E303B),
    playIcon: Color(0xFFBAC3FF),
    readScrim: Color(0x99000000),
    snackbarBackground: Color(0xFF2A2B33),
    snackbarForeground: Color(0xFFE2E2E9),
    snackbarAccent: Color(0xFFBAC3FF),
    snackbarIcon: Color(0xFFBAC3FF),
    snackbarBorder: Color(0xFF3B3C47),
    deleteTrack: Color(0xFF93000A),
    deleteTrackForeground: Color(0xFFFFFFFF),
    deleteTrackBorder: Color(0x66B3261E),
    fabBackground: Color(0xFFBAC3FF),
    fabForeground: Color(0xFF192A6B),
    fabShadow: [
      BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 8)),
    ],
    headerBackground: Color(0xE6111318),
    headerBorder: Color(0x992E303B),
    headerShadow: [
      BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 2)),
    ],
    brandText: Color(0xFFF0F0F5),
    headerIcon: Color(0xFFBAC3FF),
    headerMoreIcon: Color(0xFFC4C6D0),
    avatarBackground: Color(0xFFBAC3FF),
    avatarForeground: Color(0xFF192A6B),
    navBackground: Color(0xE6111318),
    navBorder: Color(0x992E303B),
    navSelected: Color(0xFFBAC3FF),
    navUnselected: Color(0xFF90909A),
    navIndicator: Color(0x33BAC3FF),
    pendingChip: SourceChipStyle(
      background: Color(0xFF322C47),
      foreground: Color(0xFFD0BCFF),
      border: Color(0xFF322C47),
      iconColor: Color(0xFFBAC3FF),
    ),
  );

  @override
  BookmarkPalette copyWith({
    Color? cardBackground,
    Color? cardBorder,
    Color? cardBorderHover,
    List<BoxShadow>? cardShadow,
    double? thumbnailRadius,
    Color? thumbnailBackground,
    Color? thumbnailBorder,
    List<BoxShadow>? thumbnailShadow,
    Color? mutedFill,
    Color? mutedFillDeep,
    Color? hairline,
    Color? titleText,
    Color? subtitleText,
    Color? accentText,
    Color? metaText,
    Color? metaIcon,
    Color? subtleText,
    Color? favorite,
    SourceChipStyle? badge,
    SourceChipStyle? sortPill,
    SourceChipStyle? filterSelected,
    SourceChipStyle? filterUnselected,
    Map<BookmarkSource, Color>? filterIcons,
    Map<BookmarkSource, SourceChipStyle>? chips,
    Color? playScrim,
    Color? playCircle,
    Color? playCircleBorder,
    Color? playIcon,
    Color? readScrim,
    Color? snackbarBackground,
    Color? snackbarForeground,
    Color? snackbarAccent,
    Color? snackbarIcon,
    Color? snackbarBorder,
    Color? deleteTrack,
    Color? deleteTrackForeground,
    Color? deleteTrackBorder,
    Color? fabBackground,
    Color? fabForeground,
    List<BoxShadow>? fabShadow,
    Color? headerBackground,
    Color? headerBorder,
    List<BoxShadow>? headerShadow,
    Color? brandText,
    Color? headerIcon,
    Color? headerMoreIcon,
    Color? avatarBackground,
    Color? avatarForeground,
    Color? navBackground,
    Color? navBorder,
    Color? navSelected,
    Color? navUnselected,
    Color? navIndicator,
    SourceChipStyle? pendingChip,
  }) => BookmarkPalette(
    cardBackground: cardBackground ?? this.cardBackground,
    cardBorder: cardBorder ?? this.cardBorder,
    cardBorderHover: cardBorderHover ?? this.cardBorderHover,
    cardShadow: cardShadow ?? this.cardShadow,
    thumbnailRadius: thumbnailRadius ?? this.thumbnailRadius,
    thumbnailBackground: thumbnailBackground ?? this.thumbnailBackground,
    thumbnailBorder: thumbnailBorder ?? this.thumbnailBorder,
    thumbnailShadow: thumbnailShadow ?? this.thumbnailShadow,
    mutedFill: mutedFill ?? this.mutedFill,
    mutedFillDeep: mutedFillDeep ?? this.mutedFillDeep,
    hairline: hairline ?? this.hairline,
    titleText: titleText ?? this.titleText,
    subtitleText: subtitleText ?? this.subtitleText,
    accentText: accentText ?? this.accentText,
    metaText: metaText ?? this.metaText,
    metaIcon: metaIcon ?? this.metaIcon,
    subtleText: subtleText ?? this.subtleText,
    favorite: favorite ?? this.favorite,
    badge: badge ?? this.badge,
    sortPill: sortPill ?? this.sortPill,
    filterSelected: filterSelected ?? this.filterSelected,
    filterUnselected: filterUnselected ?? this.filterUnselected,
    filterIcons: filterIcons ?? this.filterIcons,
    chips: chips ?? this.chips,
    playScrim: playScrim ?? this.playScrim,
    playCircle: playCircle ?? this.playCircle,
    playCircleBorder: playCircleBorder ?? this.playCircleBorder,
    playIcon: playIcon ?? this.playIcon,
    readScrim: readScrim ?? this.readScrim,
    snackbarBackground: snackbarBackground ?? this.snackbarBackground,
    snackbarForeground: snackbarForeground ?? this.snackbarForeground,
    snackbarAccent: snackbarAccent ?? this.snackbarAccent,
    snackbarIcon: snackbarIcon ?? this.snackbarIcon,
    snackbarBorder: snackbarBorder ?? this.snackbarBorder,
    deleteTrack: deleteTrack ?? this.deleteTrack,
    deleteTrackForeground: deleteTrackForeground ?? this.deleteTrackForeground,
    deleteTrackBorder: deleteTrackBorder ?? this.deleteTrackBorder,
    fabBackground: fabBackground ?? this.fabBackground,
    fabForeground: fabForeground ?? this.fabForeground,
    fabShadow: fabShadow ?? this.fabShadow,
    headerBackground: headerBackground ?? this.headerBackground,
    headerBorder: headerBorder ?? this.headerBorder,
    headerShadow: headerShadow ?? this.headerShadow,
    brandText: brandText ?? this.brandText,
    headerIcon: headerIcon ?? this.headerIcon,
    headerMoreIcon: headerMoreIcon ?? this.headerMoreIcon,
    avatarBackground: avatarBackground ?? this.avatarBackground,
    avatarForeground: avatarForeground ?? this.avatarForeground,
    navBackground: navBackground ?? this.navBackground,
    navBorder: navBorder ?? this.navBorder,
    navSelected: navSelected ?? this.navSelected,
    navUnselected: navUnselected ?? this.navUnselected,
    navIndicator: navIndicator ?? this.navIndicator,
    pendingChip: pendingChip ?? this.pendingChip,
  );

  @override
  BookmarkPalette lerp(ThemeExtension<BookmarkPalette>? other, double t) {
    if (other is! BookmarkPalette) return this;
    return BookmarkPalette(
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      cardBorderHover: Color.lerp(cardBorderHover, other.cardBorderHover, t)!,
      cardShadow: BoxShadow.lerpList(cardShadow, other.cardShadow, t)!,
      thumbnailRadius: lerpDouble(thumbnailRadius, other.thumbnailRadius, t)!,
      thumbnailBackground: Color.lerp(
        thumbnailBackground,
        other.thumbnailBackground,
        t,
      )!,
      thumbnailBorder: Color.lerp(thumbnailBorder, other.thumbnailBorder, t)!,
      thumbnailShadow: BoxShadow.lerpList(
        thumbnailShadow,
        other.thumbnailShadow,
        t,
      )!,
      mutedFill: Color.lerp(mutedFill, other.mutedFill, t)!,
      mutedFillDeep: Color.lerp(mutedFillDeep, other.mutedFillDeep, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      titleText: Color.lerp(titleText, other.titleText, t)!,
      subtitleText: Color.lerp(subtitleText, other.subtitleText, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      metaText: Color.lerp(metaText, other.metaText, t)!,
      metaIcon: Color.lerp(metaIcon, other.metaIcon, t)!,
      subtleText: Color.lerp(subtleText, other.subtleText, t)!,
      favorite: Color.lerp(favorite, other.favorite, t)!,
      badge: SourceChipStyle.lerp(badge, other.badge, t),
      sortPill: SourceChipStyle.lerp(sortPill, other.sortPill, t),
      filterSelected: SourceChipStyle.lerp(
        filterSelected,
        other.filterSelected,
        t,
      ),
      filterUnselected: SourceChipStyle.lerp(
        filterUnselected,
        other.filterUnselected,
        t,
      ),
      filterIcons: {
        for (final s in BookmarkSource.values)
          s: Color.lerp(filterIcons[s], other.filterIcons[s], t)!,
      },
      chips: {
        for (final s in BookmarkSource.values)
          s: SourceChipStyle.lerp(chips[s]!, other.chips[s]!, t),
      },
      playScrim: Color.lerp(playScrim, other.playScrim, t)!,
      playCircle: Color.lerp(playCircle, other.playCircle, t)!,
      playCircleBorder: Color.lerp(
        playCircleBorder,
        other.playCircleBorder,
        t,
      )!,
      playIcon: Color.lerp(playIcon, other.playIcon, t)!,
      readScrim: Color.lerp(readScrim, other.readScrim, t)!,
      snackbarBackground: Color.lerp(
        snackbarBackground,
        other.snackbarBackground,
        t,
      )!,
      snackbarForeground: Color.lerp(
        snackbarForeground,
        other.snackbarForeground,
        t,
      )!,
      snackbarAccent: Color.lerp(snackbarAccent, other.snackbarAccent, t)!,
      snackbarIcon: Color.lerp(snackbarIcon, other.snackbarIcon, t)!,
      snackbarBorder: Color.lerp(snackbarBorder, other.snackbarBorder, t)!,
      deleteTrack: Color.lerp(deleteTrack, other.deleteTrack, t)!,
      deleteTrackForeground: Color.lerp(
        deleteTrackForeground,
        other.deleteTrackForeground,
        t,
      )!,
      deleteTrackBorder: Color.lerp(
        deleteTrackBorder,
        other.deleteTrackBorder,
        t,
      )!,
      fabBackground: Color.lerp(fabBackground, other.fabBackground, t)!,
      fabForeground: Color.lerp(fabForeground, other.fabForeground, t)!,
      fabShadow: BoxShadow.lerpList(fabShadow, other.fabShadow, t)!,
      headerBackground: Color.lerp(
        headerBackground,
        other.headerBackground,
        t,
      )!,
      headerBorder: Color.lerp(headerBorder, other.headerBorder, t)!,
      headerShadow: BoxShadow.lerpList(headerShadow, other.headerShadow, t)!,
      brandText: Color.lerp(brandText, other.brandText, t)!,
      headerIcon: Color.lerp(headerIcon, other.headerIcon, t)!,
      headerMoreIcon: Color.lerp(headerMoreIcon, other.headerMoreIcon, t)!,
      avatarBackground: Color.lerp(
        avatarBackground,
        other.avatarBackground,
        t,
      )!,
      avatarForeground: Color.lerp(
        avatarForeground,
        other.avatarForeground,
        t,
      )!,
      navBackground: Color.lerp(navBackground, other.navBackground, t)!,
      navBorder: Color.lerp(navBorder, other.navBorder, t)!,
      navSelected: Color.lerp(navSelected, other.navSelected, t)!,
      navUnselected: Color.lerp(navUnselected, other.navUnselected, t)!,
      navIndicator: Color.lerp(navIndicator, other.navIndicator, t)!,
      pendingChip: SourceChipStyle.lerp(pendingChip, other.pendingChip, t),
    );
  }
}
