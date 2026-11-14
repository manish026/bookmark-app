import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late Harness h;
  late ProviderContainer container;

  setUp(() {
    h = Harness();
    container = ProviderContainer(
      overrides: [
        bookmarkRepositoryProvider.overrideWithValue(h.repo),
        metadataFetcherProvider.overrideWithValue(h.fetcher),
      ],
    );
    addTearDown(container.dispose);
  });

  AddBookmarkState read() => container.read(addBookmarkControllerProvider);

  test('starts idle', () {
    expect(read(), isA<AddIdle>());
  });

  test('success passes through saving and carries the bookmark', () async {
    final states = <AddBookmarkState>[];
    container.listen(addBookmarkControllerProvider, (_, n) => states.add(n));
    await container
        .read(addBookmarkControllerProvider.notifier)
        .submit('https://example.com/a', SavedFrom.add);
    expect(states.first, isA<AddSaving>());
    final last = states.last;
    expect(last, isA<AddSuccess>());
    expect(
      (last as AddSuccess).bookmark.normalizedUrl,
      'https://example.com/a',
    );
  });

  test('invalid url gives the friendly message', () async {
    await container
        .read(addBookmarkControllerProvider.notifier)
        .submit('nope', SavedFrom.add);
    expect((read() as AddError).message, "That doesn't look like a web link");
  });

  test('offline failure is mapped', () async {
    h.repo.upsertFailure = const Offline();
    await container
        .read(addBookmarkControllerProvider.notifier)
        .submit('https://example.com/a', SavedFrom.add);
    expect((read() as AddError).message, failureMessage(const Offline()));
  });

  test('failureMessage covers every failure with non-empty text', () {
    for (final f in const <Failure>[
      InvalidUrl(),
      Offline(),
      Unauthenticated(),
      PermissionDenied(),
      NotFound(),
      MetadataUnavailable(),
      Cancelled(),
      InvalidInput(),
      Unknown(),
    ]) {
      expect(failureMessage(f), isNotEmpty);
    }
    expect(
      failureMessage(const InvalidUrl()),
      "That doesn't look like a web link",
    );
  });
}
