import 'dart:async';

import 'package:features_bookmarks/src/lesson/lesson_screen.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:features_bookmarks/src/topics/topic_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One card for each subject several saved links share, or how to get one.
/// Takes no space when the app has no service to make them.
class ForYou extends ConsumerWidget {
  const ForYou({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(topicCardsProvider);
    if (ref.watch(topicsProvider) == null ||
        ref.watch(lessonsProvider) == null) {
      return const SizedBox.shrink();
    }
    final palette = BookmarkPalette.of(context);
    final hindi = Localizations.localeOf(context).languageCode == 'hi';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Semantics(
            header: true,
            child: Text(
              'For you',
              style: headlineStyle(17, height: 22, color: palette.titleText),
            ),
          ),
        ),
        if (cards.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Save 2 or more links on the same subject to read or hear them '
              'as one piece.',
              style: sansStyle(13, height: 18, color: palette.subtitleText),
            ),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final card in cards) _Card(card: card, hindi: hindi),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.card, required this.hindi});

  final TopicCard card;
  final bool hindi;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final name = hindi ? card.topic.hi : card.topic.en;
    void open({required bool listen}) =>
        unawaited(LessonScreen.showTopic(context, card, listen: listen));
    return Container(
      key: ValueKey(card.topic.id),
      width: 272,
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: palette.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: palette.cardBorder.a == 0
            ? null
            : Border.all(color: palette.cardBorder),
        boxShadow: palette.cardShadow,
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: headlineStyle(17, height: 23, color: palette.titleText),
          ),
          const SizedBox(height: 4),
          Text(
            topicSourcesLabel(card.links),
            style: sansStyle(13, height: 18, color: palette.subtitleText),
          ),
          const Spacer(),
          // Wraps when the phone's text is large.
          Wrap(
            children: [
              TextButton.icon(
                onPressed: () => open(listen: false),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: Text('Read', semanticsLabel: 'Read $name'),
              ),
              TextButton.icon(
                onPressed: () => open(listen: true),
                icon: const Icon(Icons.headphones_outlined, size: 18),
                label: Text('Listen', semanticsLabel: 'Listen to $name'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
