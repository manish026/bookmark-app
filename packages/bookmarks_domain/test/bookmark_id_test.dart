import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:test/test.dart';

void main() {
  test('is the SHA-256 hex of the normalised URL', () {
    // echo -n "https://example.com/" | shasum -a 256
    expect(
      bookmarkIdFor('https://example.com/'),
      '0f115db062b7c0dd030b16878c99dea5c354b49dc37b38eb8846179c7783e9d7',
    );
  });

  test('is 64 lowercase hex chars and deterministic', () {
    final id = bookmarkIdFor('https://a.com/x');
    expect(id, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(bookmarkIdFor('https://a.com/x'), id);
    expect(bookmarkIdFor('https://a.com/y'), isNot(id));
  });
}
