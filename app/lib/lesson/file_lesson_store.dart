import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bookmarks_domain/bookmarks_domain.dart';

/// [LessonStore] in files: one folder per link under [root].
class FileLessonStore implements LessonStore {
  /// Creates a store in [root], which need not exist yet.
  FileLessonStore(this.root, {this.maxAudioBytes = 200 * 1024 * 1024});

  /// Folder of all lessons.
  final Directory root;

  /// Most speech kept; the oldest goes first.
  final int maxAudioBytes;

  // Encoded and prefixed, so an id is always one plain folder name.
  String _folder(String id) => '${root.path}/b_${Uri.encodeComponent(id)}';

  File _file(String id, String name) => File('${_folder(id)}/$name');

  @override
  Future<Lesson?> lesson(String bookmarkId, LessonLanguage language) =>
      _read(_file(bookmarkId, '${language.name}.json'), (json) {
        final lesson = Lesson.fromJson(json);
        return lesson.parts.isEmpty ? null : lesson;
      });

  @override
  Future<void> saveLesson(String bookmarkId, Lesson lesson) async {
    final language = lesson.language.name;
    final folder = Directory(_folder(bookmarkId));
    if (folder.existsSync()) {
      for (final file in folder.listSync().whereType<File>()) {
        if (file.uri.pathSegments.last.startsWith('${language}_')) {
          await file.delete();
        }
      }
    }
    await _write(
      _file(bookmarkId, '$language.json'),
      utf8.encode(jsonEncode(lesson.toJson())),
    );
  }

  @override
  Future<String?> audio(
    String bookmarkId,
    LessonLanguage language,
    int part,
  ) async {
    final file = _file(bookmarkId, '${language.name}_$part.mp3');
    return file.existsSync() ? file.path : null;
  }

  @override
  Future<String> saveAudio(
    String bookmarkId,
    LessonLanguage language,
    int part,
    Uint8List bytes,
  ) async {
    final file = _file(bookmarkId, '${language.name}_$part.mp3');
    await _write(file, bytes);
    await _dropOldAudio(keep: file.path);
    return file.path;
  }

  @override
  Future<LessonPlace?> place(String bookmarkId, LessonLanguage language) =>
      _read(
        _file(bookmarkId, '${language.name}_place.json'),
        (json) => (
          part: json['part']! as int,
          position: Duration(milliseconds: json['ms']! as int),
        ),
      );

  @override
  Future<void> savePlace(
    String bookmarkId,
    LessonLanguage language,
    LessonPlace place,
  ) => _write(
    _file(bookmarkId, '${language.name}_place.json'),
    utf8.encode(
      jsonEncode({'part': place.part, 'ms': place.position.inMilliseconds}),
    ),
  );

  File get _languageFile => File('${root.path}/language.json');

  @override
  Future<LessonLanguage?> language() => _read(
    _languageFile,
    (json) => LessonLanguage.values.byName(json['language']! as String),
  );

  @override
  Future<void> saveLanguage(LessonLanguage language) => _write(
    _languageFile,
    utf8.encode(jsonEncode({'language': language.name})),
  );

  @override
  Future<void> delete(String bookmarkId) async {
    final folder = Directory(_folder(bookmarkId));
    if (folder.existsSync()) await folder.delete(recursive: true);
  }

  Future<T?> _read<T>(
    File file,
    T? Function(Map<String, Object?> json) parse,
  ) async {
    try {
      return parse(
        jsonDecode(await file.readAsString()) as Map<String, Object?>,
      );
    } on Object {
      return null;
    }
  }

  /// Renames a finished file into place, so a half-written one is never read.
  Future<void> _write(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(file.path);
  }

  Future<void> _dropOldAudio({required String keep}) async {
    final audio = [
      await for (final entity in root.list(recursive: true))
        if (entity is File && entity.path.endsWith('.mp3'))
          (file: entity, stat: entity.statSync()),
    ]..sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
    var total = audio.fold(0, (sum, a) => sum + a.stat.size);
    for (final a in audio) {
      if (total <= maxAudioBytes) break;
      if (a.file.path == keep) continue;
      await a.file.delete();
      total -= a.stat.size;
    }
  }
}
