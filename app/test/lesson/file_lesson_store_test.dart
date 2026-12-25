import 'dart:io';
import 'dart:typed_data';

import 'package:bookmark_app/lesson/file_lesson_store.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const en = LessonLanguage.en;
  const hi = LessonLanguage.hi;
  late Directory outer;
  late FileLessonStore store;
  setUp(() {
    outer = Directory.systemTemp.createTempSync('lessons');
    store = FileLessonStore(Directory('${outer.path}/lessons'));
  });
  tearDown(() => outer.deleteSync(recursive: true));

  Lesson lesson(LessonLanguage language, [String text = 'मक्का']) => Lesson(
    language: language,
    parts: [LessonPart(text: text, signature: 'sig')],
    tags: const ['farming'],
    source: 'notes',
  );

  test('keeps lessons, speech, places and the language', () async {
    expect(await store.lesson('a', hi), isNull);
    expect(await store.language(), isNull);
    await store.saveLesson('a', lesson(hi));
    final path = await store.saveAudio('a', hi, 0, Uint8List.fromList([7]));
    await store.savePlace('a', hi, (
      part: 2,
      position: const Duration(milliseconds: 1500),
    ));
    await store.saveLanguage(hi);
    final read = (await store.lesson('a', hi))!;
    expect(
      (read.parts.single.text, read.parts.single.signature, read.source),
      ('मक्का', 'sig', 'notes'),
    );
    expect(await store.audio('a', hi, 0), path);
    expect(File(path).readAsBytesSync(), [7]);
    expect(await store.audio('a', en, 0), isNull);
    expect((await store.place('a', hi))!.position.inMilliseconds, 1500);
    expect(await store.language(), hi);
  });

  test('a new lesson drops the old speech and place of its language', () async {
    await store.saveLesson('a', lesson(en));
    await store.saveLesson('a', lesson(hi));
    await store.saveAudio('a', en, 0, Uint8List(1));
    await store.saveAudio('a', hi, 0, Uint8List(1));
    await store.savePlace('a', en, (part: 1, position: Duration.zero));
    await store.saveLesson('a', lesson(en, 'new'));
    expect(await store.audio('a', en, 0), isNull);
    expect(await store.place('a', en), isNull);
    expect(await store.audio('a', hi, 0), isNotNull);
  });

  test('a damaged file is no lesson', () async {
    await store.saveLesson('a', lesson(en));
    final file = outer
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('en.json'));
    for (final damage in [
      '',
      '{"parts":',
      '[]',
      '{"language":"en","parts":[]}',
    ]) {
      file.writeAsStringSync(damage);
      expect(await store.lesson('a', en), isNull, reason: damage);
    }
  });

  test('no id leaves the folder', () async {
    for (final id in ['../../evil', '..', '/etc/x', 'a/b']) {
      await store.saveLesson(id, lesson(en));
      expect(await store.lesson(id, en), isNotNull);
      await store.delete(id);
      expect(await store.lesson(id, en), isNull);
    }
    expect(outer.listSync().single.path, endsWith('lessons'));
  });

  test('over the limit the oldest speech goes, never the words', () async {
    store = FileLessonStore(store.root, maxAudioBytes: 25);
    await store.saveLesson('a', lesson(en));
    for (var i = 0; i < 3; i++) {
      final path = await store.saveAudio('a', en, i, Uint8List(10));
      File(path).setLastModifiedSync(DateTime(2026, 1, i + 1));
    }
    expect(await store.audio('a', en, 0), isNull);
    expect(await store.audio('a', en, 1), isNotNull);
    expect(await store.audio('a', en, 2), isNotNull);
    expect(await store.lesson('a', en), isNotNull);
    await store.saveAudio('b', en, 0, Uint8List(99));
    expect(await store.audio('b', en, 0), isNotNull);
  });

  test('deletes one link only', () async {
    await store.saveLesson('a', lesson(en));
    await store.saveLesson('ab', lesson(en));
    await store.delete('a');
    await store.delete('never saved');
    expect(await store.lesson('a', en), isNull);
    expect(await store.lesson('ab', en), isNotNull);
  });
}
