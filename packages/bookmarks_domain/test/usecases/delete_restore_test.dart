import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  test('delete removes; undo restores exactly', () async {
    final repo = InMemoryBookmarkRepository();
    final b = bookmark(
      'https://a.com/',
      title: 'T',
      status: MetadataStatus.complete,
    );
    await repo.upsert(b);
    expect((await DeleteBookmark(repo)(b.id)).isOk, isTrue);
    expect(repo.snapshot, isEmpty);
    expect((await RestoreBookmark(repo)(b)).isOk, isTrue);
    expect(repo.snapshot.single, b);
  });

  test('deleting a missing id succeeds', () async {
    expect(
      (await DeleteBookmark(InMemoryBookmarkRepository())('x')).isOk,
      isTrue,
    );
  });

  test('repository failure is surfaced', () async {
    final repo = InMemoryBookmarkRepository()
      ..deleteFailure = const PermissionDenied();
    expect(
      (await DeleteBookmark(repo)('x')).failureOrNull,
      const PermissionDenied(),
    );
  });
}
