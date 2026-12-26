import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the For you section needs from the app.
typedef Topics = ({TopicService service, TopicStore store});

/// Seam: finds topics; null (the default) turns For you off.
final topicsProvider = Provider<Topics?>((ref) => null);

/// A topic with those of its bookmarks that still exist, newest first.
typedef TopicCard = ({Topic topic, List<Bookmark> links});

/// Waits until no more links arrive before asking for groups.
const topicDelay = Duration(seconds: 2);

/// The topics found among the saved links. Asks the service only when links
/// it has not seen were saved.
class FoundTopicsNotifier extends Notifier<List<Topic>> {
  Timer? _timer;
  Future<void> _work = Future.value();

  @override
  List<Topic> build() {
    final topics = ref.watch(topicsProvider);
    if (topics == null) return const [];
    ref
      ..onDispose(() => _timer?.cancel())
      ..listen(bookmarksProvider, (_, next) {
        final links = next.value;
        if (links == null) return;
        _timer?.cancel();
        _timer = Timer(topicDelay, () {
          _work = _work.then((_) => _find(topics, links)).catchError((
            Object e,
          ) {
            debugPrint('No topics: ${e.runtimeType}');
          });
        });
      }, fireImmediately: true);
    unawaited(_restore(topics.store));
    return const [];
  }

  Future<void> _restore(TopicStore store) async {
    final found = await store.topics();
    if (ref.mounted && state.isEmpty && found != null) state = found.topics;
  }

  Future<void> _find(Topics topics, List<Bookmark> all) async {
    if (!ref.mounted) return;
    final known = await topics.store.topics();
    if (!ref.mounted) return;
    final links = topicCandidates(all);
    final ids = {for (final l in links) l.id};
    // Links that went away need no new grouping: cards leave them out.
    if (links.length < 2 || (known?.links.containsAll(ids) ?? false)) return;
    final groups = (await topics.service.group(links)).valueOrNull;
    if (groups == null || !ref.mounted) return;
    final found = topicsFrom(groups, known?.topics ?? const []);
    state = found;
    await topics.store.saveTopics((links: ids, topics: found));
  }
}

/// The links offered for grouping: the newest with a title, not archived.
List<Bookmark> topicCandidates(List<Bookmark> all) => [
  for (final b in all)
    if (b.status != BookmarkStatus.archived &&
        (b.title?.trim().isNotEmpty ?? false))
      b,
].take(maxGroupLinks).toList();

final foundTopicsProvider = NotifierProvider<FoundTopicsNotifier, List<Topic>>(
  FoundTopicsNotifier.new,
  dependencies: [bookmarksProvider],
);

/// The cards of For you: topics that still have two links or more.
final topicCardsProvider = Provider<List<TopicCard>>((ref) {
  final all = ref.watch(bookmarksProvider).value ?? const [];
  return [
    for (final topic in ref.watch(foundTopicsProvider))
      if ([
            for (final b in all)
              if (topic.links.contains(b.id) &&
                  b.status != BookmarkStatus.archived)
                b,
          ]
          case final links when links.length > 1)
        (topic: topic, links: links),
  ];
}, dependencies: [bookmarksProvider, foundTopicsProvider]);

/// "Made from 2 pages and 1 video".
String topicSourcesLabel(List<Bookmark> links) {
  final used = links.take(maxTopicSources);
  final videos = used.where((b) => b.source == BookmarkSource.youtube).length;
  final pages = used.length - videos;
  String count(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';
  return 'From ${[if (pages > 0) count(pages, 'page'), if (videos > 0) count(videos, 'video')].join(' and ')}';
}
