import 'package:bookmark_app/digest/digest_store.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One day's saved links by topic, each topic with its summary.
class DigestSheet extends ConsumerWidget {
  /// Creates the sheet for [digest].
  const DigestSheet({required this.digest, super.key});

  /// What to show, possibly still being written.
  final Future<DailyDigest?> digest;

  /// Opens the sheet over the current screen.
  static Future<void> show(BuildContext context, Future<DailyDigest?> digest) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 720),
        builder: (_) => DigestSheet(digest: digest),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) => FutureBuilder(
    future: digest,
    builder: (context, snapshot) => switch (snapshot.data) {
      final digest? => _topics(context, ref, digest),
      _ when snapshot.connectionState == ConnectionState.done => const Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 32),
        child: Text('There is nothing to show for this day.'),
      ),
      _ => const Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Text('Grouping your links…'),
          ],
        ),
      ),
    },
  );

  Widget _topics(BuildContext context, WidgetRef ref, DailyDigest digest) {
    final palette = BookmarkPalette.of(context);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(
          digest.hindi ? 'आपका दिन, विषय के अनुसार' : 'Your day by topic',
          style: headlineStyle(22, height: 28, color: palette.titleText),
        ),
        for (final topic in digest.topics) ...[
          const SizedBox(height: 20),
          Text(
            '${topic.name} (${topic.links.length})',
            style: sansStyle(
              16,
              height: 22,
              weight: FontWeight.w600,
              color: palette.accentText,
            ),
          ),
          if ((digest.hindi ? topic.hi : null) ?? topic.en case final summary?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                summary,
                style: sansStyle(15, height: 22, color: palette.titleText),
              ),
            ),
          for (final link in topic.links)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(Icons.link, color: palette.subtleText),
              title: Text(
                link.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () =>
                  ref.read(urlOpenerProvider).open(Uri.parse(link.url)),
            ),
        ],
      ],
    );
  }
}
