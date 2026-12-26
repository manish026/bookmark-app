import 'dart:convert';
import 'dart:io';

import 'package:bookmarks_domain/bookmarks_domain.dart';

/// [TopicStore] in files under [root].
class FileTopicStore implements TopicStore {
  /// Creates a store in [root], which need not exist yet.
  const FileTopicStore(this.root);

  /// Folder of topics and notes.
  final Directory root;

  File get _topics => File('${root.path}/topics.json');

  // Encoded and prefixed, so an id is always one plain file name.
  File _notes(String id) =>
      File('${root.path}/n_${Uri.encodeComponent(id)}.txt');

  @override
  Future<FoundTopics?> topics() async {
    try {
      final json =
          jsonDecode(await _topics.readAsString()) as Map<String, Object?>;
      return (
        links: {...(json['links']! as List<Object?>).cast<String>()},
        topics: [
          for (final t in json['topics']! as List<Object?>)
            Topic.fromJson(t! as Map<String, Object?>),
        ],
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> saveTopics(FoundTopics found) => _write(
    _topics,
    jsonEncode({
      'links': [...found.links],
      'topics': [for (final t in found.topics) t.toJson()],
    }),
  );

  @override
  Future<String?> notes(String bookmarkId) async {
    try {
      return await _notes(bookmarkId).readAsString();
    } on Object {
      return null;
    }
  }

  @override
  Future<void> saveNotes(String bookmarkId, String notes) =>
      _write(_notes(bookmarkId), notes);

  @override
  Future<void> deleteNotes(String bookmarkId) async {
    final file = _notes(bookmarkId);
    if (file.existsSync()) await file.delete();
  }

  /// Renames a finished file into place, so a half-written one is never read.
  Future<void> _write(File file, String text) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(text, flush: true);
    await temporary.rename(file.path);
  }
}
