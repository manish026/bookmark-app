import 'dart:io';

import 'package:bookmark_app/lesson/file_topic_store.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory outer;
  late FileTopicStore store;
  setUp(() {
    outer = Directory.systemTemp.createTempSync('topics');
    store = FileTopicStore(Directory('${outer.path}/topics'));
  });
  tearDown(() => outer.deleteSync(recursive: true));

  test('keeps topics, and reads a damaged file as none', () async {
    expect(await store.topics(), isNull);
    await store.saveTopics((
      links: {'a', 'b', 'c'},
      topics: const [
        Topic(id: 't', en: 'Maize', hi: 'मक्का', links: ['a', 'b']),
      ],
    ));
    final found = (await store.topics())!;
    expect(found.links, {'a', 'b', 'c'});
    expect(found.topics.single.toJson(), {
      'id': 't',
      'en': 'Maize',
      'hi': 'मक्का',
      'links': ['a', 'b'],
    });
    File('${outer.path}/topics/topics.json').writeAsStringSync('{"links":');
    expect(await store.topics(), isNull);
  });

  test('keeps and deletes notes, whatever the id', () async {
    const id = '../../x/y';
    await store.saveNotes(id, 'मक्का notes');
    expect(await store.notes(id), 'मक्का notes');
    expect(outer.listSync(), hasLength(1));
    await store.deleteNotes(id);
    await store.deleteNotes(id);
    expect(await store.notes(id), isNull);
  });
}
