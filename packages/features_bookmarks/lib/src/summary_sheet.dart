import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Why there is no summary, in the user's words.
String summaryFailureMessage(Failure failure, BookmarkSource source) =>
    switch (failure) {
      InvalidInput() when source == BookmarkSource.youtube =>
        'This video has no description to summarise.',
      InvalidInput() => "This page doesn't have enough text to summarise.",
      Offline() =>
        "Couldn't get a summary right now. Check your connection or try "
            'again later.',
      _ => "Couldn't read this page. Please try again.",
    };

/// Shows one bookmark's summary, writing it first if there is none. Opening
/// the sheet is the user's request: nothing is summarised before that.
class SummarySheet extends ConsumerStatefulWidget {
  const SummarySheet({required this.bookmark, super.key});

  final Bookmark bookmark;

  static Future<void> show(BuildContext context, Bookmark bookmark) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 720),
        builder: (_) => SummarySheet(bookmark: bookmark),
      );

  @override
  ConsumerState<SummarySheet> createState() => _SummarySheetState();
}

class _SummarySheetState extends ConsumerState<SummarySheet> {
  Result<LinkSummary>? _result;
  bool? _hindi;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final summarize = ref.read(summarizeBookmarkProvider);
    if (summarize == null) return;
    final result = await summarize(widget.bookmark);
    if (mounted) setState(() => _result = result);
  }

  void _retry() {
    setState(() => _result = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final bookmark = widget.bookmark;
    final summary = _result?.valueOrNull;
    final failure = _result?.failureOrNull;
    final hi = summary?.hi;
    final hindi =
        hi != null &&
        (_hindi ?? Localizations.maybeLocaleOf(context)?.languageCode == 'hi');
    final textStyle = sansStyle(16, height: 25, color: palette.titleText);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            bookmark.title ?? bookmark.normalizedUrl,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: headlineStyle(20, height: 26, color: palette.titleText),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: palette.accentText),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  // YouTube does not give apps a video's subtitles.
                  bookmark.source == BookmarkSource.youtube
                      ? 'Summary of the description'
                      : 'Summary',
                  style: sansStyle(
                    13,
                    height: 18,
                    weight: FontWeight.w600,
                    color: palette.accentText,
                  ),
                ),
              ),
              if (hi != null)
                TextButton(
                  onPressed: () => setState(() => _hindi = !hindi),
                  child: Text(hindi ? 'English' : 'हिन्दी'),
                )
              else
                const SizedBox(height: 48),
            ],
          ),
          const SizedBox(height: 4),
          if (summary != null)
            for (final line in (hindi ? hi : summary.en).split('\n'))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _Line(
                  line,
                  locale: Locale(hindi ? 'hi' : 'en'),
                  style: textStyle,
                ),
              )
          else if (failure != null) ...[
            Text(
              summaryFailureMessage(failure, bookmark.source),
              style: textStyle,
            ),
            // The same page will not have more text a second later.
            if (failure is! InvalidInput)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _retry,
                  child: const Text('Try again'),
                ),
              ),
          ] else
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Reading and summarising…', style: textStyle),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One line of a summary; a line that starts with a bullet is indented.
class _Line extends StatelessWidget {
  const _Line(this.line, {required this.locale, required this.style});

  final String line;
  final Locale locale;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (!line.startsWith('• ')) {
      return Text(
        line,
        locale: locale,
        style: style.copyWith(fontWeight: FontWeight.w600),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Text('•  ', style: style)),
        Expanded(
          child: Text(line.substring(2), locale: locale, style: style),
        ),
      ],
    );
  }
}
