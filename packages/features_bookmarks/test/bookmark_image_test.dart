import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('isSafeImageUrl', () {
    for (final url in [
      'https://cdn.example.com/a.jpg',
      'https://img.example.com:8443/a.jpg?x=1',
      'https://locally.example.com/a.jpg',
    ]) {
      test('allows $url', () => expect(isSafeImageUrl(url), isTrue));
    }
    for (final url in [
      'http://cdn.example.com/a.jpg',
      'ftp://cdn.example.com/a.jpg',
      'file:///etc/passwd',
      'data:image/png;base64,AAAA',
      '//cdn.example.com/a.jpg',
      'https:///a.jpg',
      'not a url',
      'https://localhost/a.jpg',
      'https://localhost./a.jpg',
      'https://api.localhost/a.jpg',
      'https://printer.local/a.jpg',
      'https://nas.internal/a.jpg',
      'https://127.0.0.1/a.jpg',
      'https://10.0.0.1/a.jpg',
      'https://192.168.1.1/a.jpg',
      'https://169.254.169.254/latest',
      'https://8.8.8.8/a.jpg',
      'https://2130706433/a.jpg',
      'https://0x7f.1/a.jpg',
      'https://[::1]/a.jpg',
      'https://[fd00::1]/a.jpg',
      'https://[::ffff:127.0.0.1]/a.jpg',
    ]) {
      test('refuses $url', () => expect(isSafeImageUrl(url), isFalse));
    }
  });

  group('BookmarkImage', () {
    late List<String> loaded;

    Future<void> show(WidgetTester tester, String? imageUrl) async {
      loaded = [];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookmarkImageBuilderProvider.overrideWithValue((
              context,
              url,
              placeholder,
            ) {
              loaded.add(url);
              return SizedBox(key: ValueKey('img:$url'));
            }),
          ],
          child: MaterialApp(
            home: BookmarkImage(source: BookmarkSource.web, imageUrl: imageUrl),
          ),
        ),
      );
    }

    testWidgets('loads a safe https image', (tester) async {
      await show(tester, 'https://cdn.example.com/a.jpg');
      expect(loaded, ['https://cdn.example.com/a.jpg']);
    });

    for (final url in [
      'http://cdn.example.com/a.jpg',
      'https://192.168.0.10/cam.jpg',
      'https://localhost/a.jpg',
      'https://[::1]/a.jpg',
    ]) {
      testWidgets('refuses $url and shows the placeholder', (tester) async {
        await show(tester, url);
        expect(loaded, isEmpty);
        expect(find.byIcon(Icons.language), findsOneWidget);
      });
    }

    testWidgets('null and empty show the placeholder', (tester) async {
      await show(tester, null);
      expect(loaded, isEmpty);
      await show(tester, '');
      expect(loaded, isEmpty);
      expect(find.byIcon(Icons.language), findsOneWidget);
    });
  });
}
