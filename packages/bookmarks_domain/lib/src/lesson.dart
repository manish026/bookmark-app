import 'dart:typed_data';

import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:core/core.dart';

/// A language lessons are taught in.
enum LessonLanguage {
  /// English.
  en,

  /// Hindi.
  hi,
}

/// One idea of a lesson: a few spoken sentences.
final class LessonPart {
  /// Creates a part.
  const LessonPart({
    required this.text,
    required this.signature,
    this.heading,
    this.refs = const [],
  });

  /// Reads [toJson]'s output.
  factory LessonPart.fromJson(Map<String, Object?> json) => LessonPart(
    text: json['text']! as String,
    signature: json['sig']! as String,
    heading: json['heading'] as String?,
    refs: [...(json['refs'] as List<Object?>? ?? []).cast<int>()],
  );

  /// The words, shown and spoken.
  final String text;

  /// Proves to the service that it wrote [text]; it speaks nothing else.
  final String signature;

  /// Shown above the text, in a piece made from several links.
  final String? heading;

  /// Positions in [Lesson.sources] of the links this comes from.
  final List<int> refs;

  /// JSON, as the service sends it.
  Map<String, Object?> toJson() => {
    'text': text,
    'sig': signature,
    'heading': ?heading,
    if (refs.isNotEmpty) 'refs': refs,
  };
}

/// A bookmark a piece was made from. Kept with the piece, so a reference
/// still opens after the bookmark is deleted.
final class LessonSource {
  /// Creates a source.
  const LessonSource({
    required this.id,
    required this.url,
    required this.title,
    required this.used,
  });

  /// The source for [link].
  LessonSource.of(Bookmark link, {required this.used})
    : id = link.id,
      url = link.normalizedUrl,
      title = link.title ?? link.siteName ?? link.normalizedUrl;

  /// Reads [toJson]'s output.
  factory LessonSource.fromJson(Map<String, Object?> json) => LessonSource(
    id: json['id']! as String,
    url: json['url']! as String,
    title: json['title']! as String,
    used: json['used']! as bool,
  );

  /// The bookmark's id.
  final String id;

  /// Address to open.
  final String url;

  /// Title shown.
  final String title;

  /// False when the link could not be read and was left out.
  final bool used;

  /// JSON for storing.
  Map<String, Object?> toJson() => {
    'id': id,
    'url': url,
    'title': title,
    'used': used,
  };
}

/// A link explained in simple words.
final class Lesson {
  /// Creates a lesson.
  const Lesson({
    required this.language,
    required this.parts,
    this.tags = const [],
    this.source,
    this.title,
    this.sources = const [],
  });

  /// Reads [toJson]'s output; throws when it is damaged.
  factory Lesson.fromJson(Map<String, Object?> json) => Lesson(
    language: LessonLanguage.values.byName(json['language']! as String),
    parts: [
      for (final p in json['parts']! as List<Object?>)
        LessonPart.fromJson(p! as Map<String, Object?>),
    ],
    tags: (json['tags'] as List<Object?>? ?? []).whereType<String>().toList(),
    source: json['source'] as String?,
    title: json['title'] as String?,
    sources: [
      for (final s in json['sources'] as List<Object?>? ?? [])
        LessonSource.fromJson(s! as Map<String, Object?>),
    ],
  );

  /// Language of every part.
  final LessonLanguage language;

  /// In spoken order, never empty.
  final List<LessonPart> parts;

  /// Suggested topic tags, not yet normalised.
  final List<String> tags;

  /// What the lesson was written from: the page's text or a video's notes.
  /// Kept so that questions do not need the link read again.
  final String? source;

  /// Its own title, when made from several links.
  final String? title;

  /// The links it was made from, when there are several: used ones first.
  final List<LessonSource> sources;

  /// The same lesson, made from [sources].
  Lesson withSources(List<LessonSource> sources) => Lesson(
    language: language,
    parts: parts,
    tags: tags,
    source: source,
    title: title,
    sources: sources,
  );

  /// JSON for storing.
  Map<String, Object?> toJson() => {
    'language': language.name,
    'parts': [for (final p in parts) p.toJson()],
    'tags': tags,
    'source': source,
    'title': ?title,
    if (sources.isNotEmpty) 'sources': [for (final s in sources) s.toJson()],
  };
}

/// Writes and speaks lessons. Implemented by the `metadata` package.
abstract interface class LessonService {
  /// Never throws. [Offline] when trying later may help, [InvalidInput] when
  /// the link has nothing to teach from, [Unknown] for anything else.
  Future<Result<Lesson>> write(Bookmark bookmark, LessonLanguage language);

  /// [part] as MP3. Never throws. [InvalidInput] when the service did not
  /// write it (its key changed since): the lesson must be written again.
  Future<Result<Uint8List>> speak(LessonPart part, LessonLanguage language);
}

/// Where a lesson was left.
typedef LessonPlace = ({int part, Duration position});

/// Keeps lessons and their speech on the device. Reads never throw: what
/// cannot be read is null.
abstract interface class LessonStore {
  /// The stored lesson, or null.
  Future<Lesson?> lesson(String bookmarkId, LessonLanguage language);

  /// Stores [lesson], dropping the speech of an earlier one in its language.
  Future<void> saveLesson(String bookmarkId, Lesson lesson);

  /// Path of the speech of part number [part], or null.
  Future<String?> audio(String bookmarkId, LessonLanguage language, int part);

  /// Stores speech and returns its path.
  Future<String> saveAudio(
    String bookmarkId,
    LessonLanguage language,
    int part,
    Uint8List bytes,
  );

  /// Where the lesson was left, or null.
  Future<LessonPlace?> place(String bookmarkId, LessonLanguage language);

  /// Stores where the lesson was left.
  Future<void> savePlace(
    String bookmarkId,
    LessonLanguage language,
    LessonPlace place,
  );

  /// The language chosen last, or null.
  Future<LessonLanguage?> language();

  /// Remembers the chosen language.
  Future<void> saveLanguage(LessonLanguage language);

  /// Removes everything about one link.
  Future<void> delete(String bookmarkId);
}
