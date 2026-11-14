import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:material_ui/material_ui.dart';

/// Colours of one source chip.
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

  /// Outline colour.
  final Color border;

  /// Source icon colour.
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

/// Bookmark-specific colours that the Material [ColorScheme] has no role for.
/// Registered as a theme extension by the app theme; [of] falls back to a
/// light default so widgets render without it.
@immutable
class BookmarkPalette extends ThemeExtension<BookmarkPalette> {
  /// Creates a palette.
  const BookmarkPalette({
    required this.cardBorder,
    required this.cardBorderHover,
    required this.cardShadow,
    required this.mutedFill,
    required this.mutedFillDeep,
    required this.hairline,
    required this.accentText,
    required this.subtleText,
    required this.snackbarBackground,
    required this.snackbarForeground,
    required this.snackbarAccent,
    required this.deleteTrack,
    required this.deleteTrackForeground,
    required this.chips,
  });

  /// Card outline.
  final Color cardBorder;

  /// Card outline while hovered.
  final Color cardBorderHover;

  /// Soft card shadow.
  final List<BoxShadow> cardShadow;

  /// Muted fill (search field, placeholders).
  final Color mutedFill;

  /// Deeper muted fill.
  final Color mutedFillDeep;

  /// Hairline divider.
  final Color hairline;

  /// Accent colour for subtitles.
  final Color accentText;

  /// Tertiary text and icons.
  final Color subtleText;

  /// Snackbar fill.
  final Color snackbarBackground;

  /// Snackbar text.
  final Color snackbarForeground;

  /// Snackbar action text.
  final Color snackbarAccent;

  /// Swipe-to-delete background.
  final Color deleteTrack;

  /// Swipe-to-delete icon and label.
  final Color deleteTrackForeground;

  /// Chip colours per source.
  final Map<BookmarkSource, SourceChipStyle> chips;

  /// Chip colours for [source].
  SourceChipStyle sourceChip(BookmarkSource source) => chips[source]!;

  /// The palette of the nearest theme, or a default matching its brightness.
  static BookmarkPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<BookmarkPalette>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// Light variant.
  static const light = BookmarkPalette(
    cardBorder: Color(0xFFEBE2D5),
    cardBorderHover: Color(0xFFD9C2B9),
    cardShadow: [
      BoxShadow(color: Color(0x0F2D2420), blurRadius: 12, offset: Offset(0, 2)),
    ],
    mutedFill: Color(0xFFFFF1ED),
    mutedFillDeep: Color(0xFFEDE0DC),
    hairline: Color(0xFFF3E5E2),
    accentText: Color(0xFF713617),
    subtleText: Color(0xFF86736B),
    snackbarBackground: Color(0xFF211A18),
    snackbarForeground: Color(0xFFFFF8F6),
    snackbarAccent: Color(0xFFFFB694),
    deleteTrack: Color(0xFFFFDAD6),
    deleteTrackForeground: Color(0xFF93000A),
    chips: {
      BookmarkSource.youtube: SourceChipStyle(
        background: Color(0xFFFFDAD6),
        foreground: Color(0xFF713617),
        border: Color(0xFFF0BDB6),
        iconColor: Color(0xFFBA1A1A),
      ),
      BookmarkSource.reddit: SourceChipStyle(
        background: Color(0xFFD7E7CF),
        foreground: Color(0xFF3C4B38),
        border: Color(0xFFBBCBB3),
        iconColor: Color(0xFF3C4B38),
      ),
      BookmarkSource.instagram: SourceChipStyle(
        background: Color(0xFFFFD9E2),
        foreground: Color(0xFF5B1A30),
        border: Color(0xFFE8B8C4),
        iconColor: Color(0xFFA8325A),
      ),
      BookmarkSource.substack: SourceChipStyle(
        background: Color(0xFFFFDBC7),
        foreground: Color(0xFF713617),
        border: Color(0xFFD9C2B9),
        iconColor: Color(0xFF9E5A38),
      ),
      BookmarkSource.x: SourceChipStyle(
        background: Color(0xFFEDE0DC),
        foreground: Color(0xFF211A18),
        border: Color(0xFFD9C2B9),
        iconColor: Color(0xFF211A18),
      ),
      BookmarkSource.web: SourceChipStyle(
        background: Color(0xFFFFDBC7),
        foreground: Color(0xFF713617),
        border: Color(0xFFD9C2B9),
        iconColor: Color(0xFF713617),
      ),
    },
  );

  /// Dark variant.
  static const dark = BookmarkPalette(
    cardBorder: Color(0xFF4A3D37),
    cardBorderHover: Color(0xFF6B5A51),
    cardShadow: [
      BoxShadow(color: Color(0x4D000000), blurRadius: 12, offset: Offset(0, 2)),
    ],
    mutedFill: Color(0xFF2D2421),
    mutedFillDeep: Color(0xFF3B3330),
    hairline: Color(0xFF3B3330),
    accentText: Color(0xFFFFDBC7),
    subtleText: Color(0xFFA08D85),
    snackbarBackground: Color(0xFFEDE0DC),
    snackbarForeground: Color(0xFF211A18),
    snackbarAccent: Color(0xFF7A3B1D),
    deleteTrack: Color(0xFF93000A),
    deleteTrackForeground: Color(0xFFFFDAD6),
    chips: {
      BookmarkSource.youtube: SourceChipStyle(
        background: Color(0xFF5C1A14),
        foreground: Color(0xFFFFDAD6),
        border: Color(0xFF8C3A31),
        iconColor: Color(0xFFFFB4AB),
      ),
      BookmarkSource.reddit: SourceChipStyle(
        background: Color(0xFF2A3827),
        foreground: Color(0xFFD7E7CF),
        border: Color(0xFF4B5C47),
        iconColor: Color(0xFFBBCBB3),
      ),
      BookmarkSource.instagram: SourceChipStyle(
        background: Color(0xFF5A1F33),
        foreground: Color(0xFFFFD9E2),
        border: Color(0xFF86394F),
        iconColor: Color(0xFFFFB1C8),
      ),
      BookmarkSource.substack: SourceChipStyle(
        background: Color(0xFF4B2810),
        foreground: Color(0xFFFFDBC7),
        border: Color(0xFF6B4A38),
        iconColor: Color(0xFFFFB694),
      ),
      BookmarkSource.x: SourceChipStyle(
        background: Color(0xFF3B3330),
        foreground: Color(0xFFEDE0DC),
        border: Color(0xFF55443C),
        iconColor: Color(0xFFEDE0DC),
      ),
      BookmarkSource.web: SourceChipStyle(
        background: Color(0xFF4B2810),
        foreground: Color(0xFFFFDBC7),
        border: Color(0xFF6B4A38),
        iconColor: Color(0xFFFFB694),
      ),
    },
  );

  @override
  BookmarkPalette copyWith({
    Color? cardBorder,
    Color? cardBorderHover,
    List<BoxShadow>? cardShadow,
    Color? mutedFill,
    Color? mutedFillDeep,
    Color? hairline,
    Color? accentText,
    Color? subtleText,
    Color? snackbarBackground,
    Color? snackbarForeground,
    Color? snackbarAccent,
    Color? deleteTrack,
    Color? deleteTrackForeground,
    Map<BookmarkSource, SourceChipStyle>? chips,
  }) => BookmarkPalette(
    cardBorder: cardBorder ?? this.cardBorder,
    cardBorderHover: cardBorderHover ?? this.cardBorderHover,
    cardShadow: cardShadow ?? this.cardShadow,
    mutedFill: mutedFill ?? this.mutedFill,
    mutedFillDeep: mutedFillDeep ?? this.mutedFillDeep,
    hairline: hairline ?? this.hairline,
    accentText: accentText ?? this.accentText,
    subtleText: subtleText ?? this.subtleText,
    snackbarBackground: snackbarBackground ?? this.snackbarBackground,
    snackbarForeground: snackbarForeground ?? this.snackbarForeground,
    snackbarAccent: snackbarAccent ?? this.snackbarAccent,
    deleteTrack: deleteTrack ?? this.deleteTrack,
    deleteTrackForeground: deleteTrackForeground ?? this.deleteTrackForeground,
    chips: chips ?? this.chips,
  );

  @override
  BookmarkPalette lerp(ThemeExtension<BookmarkPalette>? other, double t) {
    if (other is! BookmarkPalette) return this;
    return BookmarkPalette(
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      cardBorderHover: Color.lerp(cardBorderHover, other.cardBorderHover, t)!,
      cardShadow: BoxShadow.lerpList(cardShadow, other.cardShadow, t)!,
      mutedFill: Color.lerp(mutedFill, other.mutedFill, t)!,
      mutedFillDeep: Color.lerp(mutedFillDeep, other.mutedFillDeep, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      subtleText: Color.lerp(subtleText, other.subtleText, t)!,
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
      deleteTrack: Color.lerp(deleteTrack, other.deleteTrack, t)!,
      deleteTrackForeground: Color.lerp(
        deleteTrackForeground,
        other.deleteTrackForeground,
        t,
      )!,
      chips: {
        for (final s in BookmarkSource.values)
          s: SourceChipStyle.lerp(chips[s]!, other.chips[s]!, t),
      },
    );
  }
}
