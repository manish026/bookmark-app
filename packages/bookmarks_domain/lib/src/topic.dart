import 'dart:convert';

import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/lesson.dart';
import 'package:core/core.dart';
import 'package:crypto/crypto.dart';

/// Most links offered for grouping; the newest are taken.
const maxGroupLinks = 60;

/// Most links one piece is made from; the newest are taken.
const maxTopicSources = 6;

/// Saved links on one subject, from which one piece can be made.
final class Topic {
  /// Creates a topic.
  const Topic({
    required this.id,
    required this.en,
    required this.hi,
    required this.links,
  });

  /// Reads [toJson]'s output; throws when it is damaged.
  factory Topic.fromJson(Map<String, Object?> json) => Topic(
    id: json['id']! as String,
    en: json['en']! as String,
    hi: json['hi']! as String,
    links: [...(json['links']! as List<Object?>).cast<String>()],
  );

  /// Stays the same while links come and go, so its piece is found again.
  final String id;

  /// Name in English.
  final String en;

  /// Name in Hindi.
  final String hi;

  /// Ids of its bookmarks, two or more.
  final List<String> links;

  /// JSON for storing.
  Map<String, Object?> toJson() => {
    'id': id,
    'en': en,
    'hi': hi,
    'links': links,
  };
}

/// Links the service found to belong together, as ids.
typedef LinkGroup = ({String en, String hi, List<String> links});

/// Whether what was made from the links [before] still fits the links [now]:
/// two or more of them are left, and that is most of them.
bool isSameTopic(Iterable<String> before, Iterable<String> now) {
  final links = now.toSet();
  final shared = before.where(links.contains).length;
  return shared > 1 && shared * 2 > before.length;
}

/// Topics for [groups]. A group that [isSameTopic] as a [known] one keeps its
/// id, so a piece already made stays with it. Other ids come from all links of
/// the group: pieces of topics that went away are still stored under theirs.
List<Topic> topicsFrom(List<LinkGroup> groups, List<Topic> known) {
  final free = [...known];
  final used = <String>{};
  return [
    for (final group in groups)
      () {
        Topic? same;
        var most = 0;
        for (final topic in free) {
          final shared = topic.links.where(group.links.contains).length;
          if (shared > most && isSameTopic(topic.links, group.links)) {
            (same, most) = (topic, shared);
          }
        }
        free.remove(same);
        var id = same?.id ?? _topicId(group.links);
        while (!used.add(id) || free.any((t) => t.id == id)) {
          id = '$id+';
        }
        return Topic(id: id, en: group.en, hi: group.hi, links: group.links);
      }(),
  ];
}

String _topicId(List<String> links) =>
    'topic-${sha256.convert(utf8.encode(([...links]..sort()).join('\n')))}';

/// Notes on one link.
typedef LinkNotes = ({Bookmark link, String notes});

/// Finds topics and writes pieces. Implemented by the `metadata` package.
/// Methods never throw and fail like [LessonService.write].
abstract interface class TopicService {
  /// Groups those of [links] that belong together; links that fit nowhere are
  /// left out.
  Future<Result<List<LinkGroup>>> group(List<Bookmark> links);

  /// What [link] says, in English.
  Future<Result<String>> notes(Bookmark link);

  /// One piece from two or more [sources]. [LessonPart.refs] are positions in
  /// [sources].
  Future<Result<Lesson>> combine(
    List<LinkNotes> sources,
    LessonLanguage language,
  );
}

/// Topics as found for the links in [links].
typedef FoundTopics = ({Set<String> links, List<Topic> topics});

/// Keeps topics and notes on the device. Reads never throw.
abstract interface class TopicStore {
  /// The topics found last, or null.
  Future<FoundTopics?> topics();

  /// Stores [found].
  Future<void> saveTopics(FoundTopics found);

  /// Notes on a link, or null.
  Future<String?> notes(String bookmarkId);

  /// Stores notes on a link.
  Future<void> saveNotes(String bookmarkId, String notes);

  /// Removes the notes on a link.
  Future<void> deleteNotes(String bookmarkId);
}

/// Makes one piece from several links. Notes are kept, so adding a link later
/// reads only that one.
class WriteTopicPiece {
  /// Creates the use case.
  const WriteTopicPiece({required this.service, required this.store});

  /// Reads links and writes pieces.
  final TopicService service;

  /// Keeps the notes.
  final TopicStore store;

  /// Never throws. [InvalidInput] when fewer than two links can be read.
  Future<Result<Lesson>> call(
    List<Bookmark> links,
    LessonLanguage language,
  ) async {
    final chosen = links.take(maxTopicSources).toList();
    final read = await Future.wait(chosen.map(_notes));
    final sources = <LinkNotes>[
      for (final (i, notes) in read.indexed)
        if (notes.valueOrNull case final text?) (link: chosen[i], notes: text),
    ];
    if (sources.length < 2) {
      final passing = read.map((r) => r.failureOrNull).whereType<Offline>();
      return Result.err(
        passing.firstOrNull ?? const InvalidInput('Fewer than two readable'),
      );
    }
    final piece = await service.combine(sources, language);
    final lesson = piece.valueOrNull;
    if (lesson == null) return piece;
    return Result.ok(
      lesson.withSources([
        for (final s in sources) LessonSource.of(s.link, used: true),
        // After the used ones, so that references still point right.
        for (final (i, notes) in read.indexed)
          if (!notes.isOk) LessonSource.of(chosen[i], used: false),
      ]),
    );
  }

  Future<Result<String>> _notes(Bookmark link) async {
    final kept = await store.notes(link.id);
    if (kept != null) return Result.ok(kept);
    final made = await service.notes(link);
    if (made.valueOrNull case final text?) {
      try {
        await store.saveNotes(link.id, text);
      } on Object {
        // Such as a full disk: they are read again next time.
      }
    }
    return made;
  }
}
