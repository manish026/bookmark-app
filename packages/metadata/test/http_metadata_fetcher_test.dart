import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metadata/metadata.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late List<Uri> calls;

  /// Builds a fetcher over a [MockClient] that records every requested URL.
  HttpMetadataFetcher fetcherFor(
    http.Response Function(http.Request request) handler, {
    Duration timeout = const Duration(seconds: 6),
    int maxBytes = 512 * 1024,
    int maxRedirects = 5,
    HostResolver resolver = publicResolver,
  }) {
    final client = MockClient((request) async {
      calls.add(request.url);
      return handler(request);
    });
    return HttpMetadataFetcher(
      client,
      resolver: resolver,
      timeout: timeout,
      maxBytes: maxBytes,
      maxRedirects: maxRedirects,
    );
  }

  setUp(() => calls = []);

  Future<List<String>> resolveTo(
    Map<String, List<String>> table,
    String host,
  ) async => table[host] ?? ['93.184.216.34'];

  void expectUnavailable(Result<Metadata> result) {
    expect(result, isA<Err<Metadata>>());
    expect(result.failureOrNull, isA<MetadataUnavailable>());
  }

  group('generic Open Graph strategy', () {
    test('parses og tags, preferring og over twitter and <title>', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('generic_article.html')),
      );
      final result = await fetcher.fetch(
        Uri.parse('https://example.com/articles/caching'),
      );

      expect(
        result.valueOrNull,
        const Metadata(
          title: 'Why Caching Is Hard & Why It Matters',
          description:
              'A deep dive into cache invalidation, naming things, and '
              'off-by-one errors.',
          imageUrl: 'https://cdn.example.com/images/cache.jpg',
          siteName: 'The Daily Example',
        ),
      );
    });

    test('sends a browser-like user agent and accept header', () async {
      late http.Request seen;
      final fetcher = fetcherFor((request) {
        seen = request;
        return htmlResponse(fixture('generic_article.html'));
      });
      await fetcher.fetch(Uri.parse('https://example.com/a'));
      expect(seen.headers['user-agent'], contains('Mozilla/5.0'));
      expect(seen.headers['accept'], contains('text/html'));
    });

    test('uses a custom user agent', () async {
      late http.Request seen;
      final client = MockClient((request) async {
        seen = request;
        return htmlResponse(fixture('generic_article.html'));
      });
      await HttpMetadataFetcher(
        client,
        resolver: publicResolver,
        userAgent: 'TestAgent/1',
      ).fetch(Uri.parse('https://example.com/a'));
      expect(seen.headers['user-agent'], 'TestAgent/1');
    });

    test('parses a Substack post and decodes numeric entities', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('substack_post.html')),
      );
      final result = await fetcher.fetch(
        Uri.parse('https://janewriter.substack.com/p/notes-on-slow-software'),
      );
      final metadata = result.valueOrNull!;
      expect(metadata.title, 'Notes on Slow Software');
      expect(metadata.description, 'On building things that take their time.');
      expect(metadata.siteName, "Jane's Newsletter");
      expect(
        metadata.imageUrl,
        startsWith('https://substackcdn.com/image/fetch/'),
      );
    });

    test('falls back to twitter tags, <title> and meta description', () async {
      const html = '''
<html><head>
<title>  Plain   Title </title>
<meta name="description" content="Plain description">
<meta name="twitter:image" content="https://img.example.com/t.png">
</head><body></body></html>''';
      final result = await fetcherFor((_) => htmlResponse(html))
          .fetch(Uri.parse('https://example.com/'));
      expect(
        result.valueOrNull,
        const Metadata(
          title: 'Plain Title',
          description: 'Plain description',
          imageUrl: 'https://img.example.com/t.png',
        ),
      );
    });

    test(
      'uses twitter:title and twitter:description when og is absent',
      () async {
        const html = '''
<html><head><title>T</title>
<meta name="twitter:title" content="Tw Title">
<meta name="twitter:description" content="Tw Desc">
</head></html>''';
        final result = await fetcherFor((_) => htmlResponse(html))
            .fetch(Uri.parse('https://example.com/'));
        expect(result.valueOrNull!.title, 'Tw Title');
        expect(result.valueOrNull!.description, 'Tw Desc');
      },
    );

    test('reads only the head, ignoring meta tags in the body', () async {
      final result = await fetcherFor(
        (_) => htmlResponse(fixture('generic_article.html')),
      ).fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull!.title, isNot('Body meta must be ignored'));
    });

    test('resolves a relative og:image against the page URL', () async {
      final result = await fetcherFor(
        (_) => htmlResponse(fixture('relative_image.html')),
      ).fetch(Uri.parse('https://example.com/blog/post'));
      expect(
        result.valueOrNull!.imageUrl,
        'https://example.com/static/img/hero.png',
      );
    });

    test(
      'resolves a relative og:image against the post-redirect URL',
      () async {
        final fetcher = fetcherFor((request) {
          if (request.url.host == 'short.test') {
            return redirectResponse('https://long.example.org/final/page');
          }
          return htmlResponse(fixture('relative_image.html'));
        });
        final result = await fetcher.fetch(Uri.parse('https://short.test/x'));
        expect(
          result.valueOrNull!.imageUrl,
          'https://long.example.org/static/img/hero.png',
        );
      },
    );

    test(
      'Instagram login wall with no og data is MetadataUnavailable',
      () async {
        final fetcher = fetcherFor(
          (_) => htmlResponse(fixture('instagram_login_wall.html')),
        );
        expectUnavailable(
          await fetcher.fetch(Uri.parse('https://www.instagram.com/p/abc/')),
        );
      },
    );

    test('X login wall with no head data is MetadataUnavailable', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('x_login_wall.html')),
      );
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://x.com/someone/status/1')),
      );
    });

    test('malformed HTML does not throw and still yields data', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('malformed.html')),
      );
      final result = await fetcher.fetch(Uri.parse('https://example.com/'));
      expect(result, isA<Ok<Metadata>>());
      expect(result.valueOrNull!.title, isNotEmpty);
      expect(result.valueOrNull!.imageUrl, 'https://example.com/ok.png');
    });

    test('ignores empty and whitespace-only values', () async {
      const html = '''
<html><head><title>Real Title</title>
<meta property="og:title" content="   ">
<meta property="og:description" content="">
<meta property="og:image" content=" ">
</head></html>''';
      final result = await fetcherFor((_) => htmlResponse(html))
          .fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull, const Metadata(title: 'Real Title'));
    });

    test('decodes entities in <title>', () async {
      const html =
          '<html><head><title>Tom &amp; Jerry &#8211; &quot;Hi&quot;</title></head></html>';
      final result = await fetcherFor((_) => htmlResponse(html))
          .fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull!.title, 'Tom & Jerry – "Hi"');
    });

    test('caps title at 300 and description at 1000 characters', () async {
      final html =
          '''
<html><head>
<meta property="og:title" content="${'t' * 500}">
<meta property="og:description" content="${'d' * 2000}">
</head></html>''';
      final result = await fetcherFor((_) => htmlResponse(html))
          .fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull!.title, hasLength(300));
      expect(result.valueOrNull!.description, hasLength(1000));
    });

    test('decodes malformed UTF-8 without throwing', () async {
      final bytes = <int>[
        ...utf8.encode('<html><head><title>Caf'),
        0xC3, // truncated multi-byte sequence
        ...utf8.encode('</title></head></html>'),
      ];
      final client = MockClient(
        (_) async => http.Response.bytes(
          bytes,
          200,
          headers: {'content-type': 'text/html'},
        ),
      );
      final result = await HttpMetadataFetcher(
        client,
        resolver: publicResolver,
      ).fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull!.title, startsWith('Caf'));
    });

    test('non-HTML content type yields MetadataUnavailable', () async {
      final fetcher = fetcherFor(
        (_) =>
            http.Response('PNG', 200, headers: {'content-type': 'image/png'}),
      );
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://example.com/a.png')),
      );
    });

    test('HTTP error status yields MetadataUnavailable', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse('<title>Nope</title>', status: 404),
      );
      expectUnavailable(await fetcher.fetch(Uri.parse('https://example.com/')));
    });

    test(
      'client exception yields MetadataUnavailable and never throws',
      () async {
        final client = MockClient(
          (_) async => throw http.ClientException('boom'),
        );
        expectUnavailable(
          await HttpMetadataFetcher(
            client,
            resolver: publicResolver,
          ).fetch(Uri.parse('https://example.com/')),
        );
      },
    );
  });

  group('YouTube strategy', () {
    test('uses oEmbed and does not fetch the page', () async {
      final fetcher = fetcherFor((request) {
        expect(request.url.host, 'www.youtube.com');
        expect(request.url.path, '/oembed');
        expect(request.url.queryParameters['format'], 'json');
        expect(
          request.url.queryParameters['url'],
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        return jsonResponse(fixture('youtube_oembed.json'));
      });
      final result = await fetcher.fetch(
        Uri.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      );

      expect(calls, hasLength(1));
      expect(
        result.valueOrNull,
        const Metadata(
          title:
              'Rick Astley - Never Gonna Give You Up (Official Video) & More',
          description: 'Rick Astley',
          imageUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
          siteName: 'YouTube',
        ),
      );
    });

    test('applies to youtu.be and m.youtube.com', () async {
      for (final url in [
        'https://youtu.be/dQw4w9WgXcQ',
        'https://m.youtube.com/watch?v=x',
      ]) {
        calls.clear();
        final fetcher = fetcherFor(
          (_) => jsonResponse(fixture('youtube_oembed.json')),
        );
        final result = await fetcher.fetch(Uri.parse(url));
        expect(calls.single.path, '/oembed', reason: url);
        expect(result.valueOrNull!.siteName, 'YouTube');
      }
    });

    test('falls through to Open Graph when oEmbed fails', () async {
      final fetcher = fetcherFor((request) {
        if (request.url.path == '/oembed') return jsonResponse('', status: 401);
        return htmlResponse(fixture('generic_article.html'));
      });
      final result = await fetcher.fetch(
        Uri.parse('https://www.youtube.com/watch?v=private'),
      );
      expect(calls.map((u) => u.path), ['/oembed', '/watch']);
      expect(result.valueOrNull!.title, 'Why Caching Is Hard & Why It Matters');
    });

    test('falls through when oEmbed JSON is garbage', () async {
      final fetcher = fetcherFor((request) {
        if (request.url.path == '/oembed') return jsonResponse('not json {');
        return htmlResponse(fixture('substack_post.html'));
      });
      final result = await fetcher.fetch(
        Uri.parse('https://www.youtube.com/watch?v=x'),
      );
      expect(result.valueOrNull!.title, 'Notes on Slow Software');
    });

    test('falls through when oEmbed JSON has no usable fields', () async {
      final fetcher = fetcherFor((request) {
        if (request.url.path == '/oembed')
          return jsonResponse('{"provider_name":"YouTube"}');
        return htmlResponse(fixture('substack_post.html'));
      });
      final result = await fetcher.fetch(
        Uri.parse('https://www.youtube.com/watch?v=x'),
      );
      expect(result.valueOrNull!.title, 'Notes on Slow Software');
    });

    test('is Err when oEmbed and page both yield nothing', () async {
      final fetcher = fetcherFor((request) {
        if (request.url.path == '/oembed') return jsonResponse('{}');
        return htmlResponse(fixture('x_login_wall.html'));
      });
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://www.youtube.com/watch?v=x')),
      );
    });

    test('does not apply to other hosts', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('generic_article.html')),
      );
      await fetcher.fetch(Uri.parse('https://notyoutube.com/watch?v=x'));
      expect(calls.single.host, 'notyoutube.com');
    });
  });

  group('Reddit strategy', () {
    test('appends .json and parses the first listing child', () async {
      final fetcher = fetcherFor(
        (_) => jsonResponse(fixture('reddit_post.json')),
      );
      final result = await fetcher.fetch(
        Uri.parse(
          'https://www.reddit.com/r/dartlang/comments/abc123/dart_314/?utm_source=share',
        ),
      );

      expect(
        calls.single.toString(),
        'https://www.reddit.com/r/dartlang/comments/abc123/dart_314.json',
      );
      expect(
        result.valueOrNull,
        const Metadata(
          title: "Dart 3.14 & records: what's new",
          description: 'r/dartlang',
          imageUrl: 'https://b.thumbs.redditmedia.com/abc.jpg?width=140&crop=smart&s=xyz',
          siteName: 'Reddit',
        ),
      );
    });

    test('ignores non-http thumbnails such as "self"', () async {
      final fetcher = fetcherFor(
        (_) => jsonResponse(fixture('reddit_self_thumbnail.json')),
      );
      final result = await fetcher.fetch(
        Uri.parse(
          'https://old.reddit.com/r/flutterdev/comments/zzz/text_only/',
        ),
      );
      expect(result.valueOrNull!.title, 'Text only post');
      expect(result.valueOrNull!.imageUrl, isNull);
    });

    test('falls through to Open Graph when the .json request fails', () async {
      final fetcher = fetcherFor((request) {
        if (request.url.path.endsWith('.json'))
          return jsonResponse('', status: 429);
        return htmlResponse(fixture('generic_article.html'));
      });
      final result = await fetcher.fetch(
        Uri.parse('https://www.reddit.com/r/x/comments/abc/title/'),
      );
      expect(calls, hasLength(2));
      expect(result.valueOrNull!.siteName, 'The Daily Example');
    });

    test('falls through when the JSON listing is empty', () async {
      final fetcher = fetcherFor((request) {
        if (request.url.path.endsWith('.json')) {
          return jsonResponse('[{"data":{"children":[]}}]');
        }
        return htmlResponse(fixture('substack_post.html'));
      });
      final result = await fetcher.fetch(
        Uri.parse('https://www.reddit.com/r/x/comments/abc/title/'),
      );
      expect(result.valueOrNull!.title, 'Notes on Slow Software');
    });

    test('does not apply to non-post reddit URLs', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('generic_article.html')),
      );
      await fetcher.fetch(Uri.parse('https://www.reddit.com/r/dartlang/'));
      expect(calls.single.path, '/r/dartlang/');
    });
  });

  group('safety', () {
    const unsafe = <String>[
      'ftp://example.com/file',
      'file:///etc/passwd',
      'http://localhost/',
      'http://localhost:3000/admin',
      'http://printer.local/',
      'http://10.1.2.3/',
      'http://172.16.5.5/',
      'http://172.31.0.1/',
      'http://192.168.0.10/',
      'http://127.0.0.1:8080/',
      'http://169.254.169.254/latest/meta-data/',
      'http://[::1]/',
      'http://[fc00::1]/',
      'http://[fd00::abcd]/',
      'http://[fe80::1]/',
    ];
    for (final url in unsafe) {
      test('blocks $url without any network call', () async {
        final fetcher = fetcherFor(
          (_) => htmlResponse(fixture('generic_article.html')),
        );
        expectUnavailable(await fetcher.fetch(Uri.parse(url)));
        expect(calls, isEmpty);
      });
    }

    test('follows a redirect to a safe URL', () async {
      final fetcher = fetcherFor((request) {
        if (request.url.path == '/old')
          return redirectResponse('/new', status: 301);
        return htmlResponse(fixture('generic_article.html'));
      });
      final result = await fetcher.fetch(Uri.parse('https://example.com/old'));
      expect(calls.map((u) => u.path), ['/old', '/new']);
      expect(result, isA<Ok<Metadata>>());
    });

    test('handles 303 and 307/308 redirects', () async {
      for (final status in [303, 307, 308]) {
        calls.clear();
        final fetcher = fetcherFor((request) {
          if (request.url.path == '/a') {
            return redirectResponse('https://example.org/b', status: status);
          }
          return htmlResponse(fixture('generic_article.html'));
        });
        final result = await fetcher.fetch(Uri.parse('https://example.com/a'));
        expect(result, isA<Ok<Metadata>>(), reason: '$status');
      }
    });

    const privateTargets = <String>[
      'http://127.0.0.1/admin',
      'http://localhost/',
      'http://192.168.1.1/',
      'http://169.254.169.254/latest/meta-data/',
      'http://[::1]/',
      'ftp://example.com/x',
    ];
    for (final target in privateTargets) {
      test('blocks redirect to $target', () async {
        final fetcher = fetcherFor((request) {
          if (request.url.host == 'example.com')
            return redirectResponse(target);
          return htmlResponse(fixture('generic_article.html'));
        });
        expectUnavailable(
          await fetcher.fetch(Uri.parse('https://example.com/go')),
        );
        expect(calls, hasLength(1));
      });
    }

    test('blocks redirect to a private IP in the middle of a chain', () async {
      final fetcher = fetcherFor((request) {
        switch (request.url.path) {
          case '/1':
            return redirectResponse('https://example.org/2');
          case '/2':
            return redirectResponse('http://10.0.0.5/secret');
          default:
            return htmlResponse(fixture('generic_article.html'));
        }
      });
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://example.com/1')),
      );
      expect(calls.map((u) => u.host), ['example.com', 'example.org']);
    });

    test(
      'blocks a private redirect issued by a strategy endpoint too',
      () async {
        final fetcher = fetcherFor((request) {
          if (request.url.path == '/oembed')
            return redirectResponse('http://127.0.0.1/x');
          return htmlResponse(fixture('x_login_wall.html'));
        });
        expectUnavailable(
          await fetcher.fetch(Uri.parse('https://www.youtube.com/watch?v=x')),
        );
        expect(calls.any((u) => u.host == '127.0.0.1'), isFalse);
      },
    );

    test('allows exactly maxRedirects redirects', () async {
      final fetcher = fetcherFor((request) {
        final n = int.tryParse(request.url.path.substring(1)) ?? 0;
        if (n < 5) return redirectResponse('/${n + 1}');
        return htmlResponse(fixture('generic_article.html'));
      });
      final result = await fetcher.fetch(Uri.parse('https://example.com/0'));
      expect(result, isA<Ok<Metadata>>());
      expect(calls, hasLength(6));
    });

    test('rejects more than maxRedirects redirects', () async {
      final fetcher = fetcherFor((request) {
        final n = int.tryParse(request.url.path.substring(1)) ?? 0;
        return redirectResponse('/${n + 1}');
      });
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://example.com/0')),
      );
      expect(calls, hasLength(6));
    });

    test('respects a custom maxRedirects', () async {
      final fetcher = fetcherFor((request) {
        final n = int.tryParse(request.url.path.substring(1)) ?? 0;
        if (n < 2) return redirectResponse('/${n + 1}');
        return htmlResponse(fixture('generic_article.html'));
      }, maxRedirects: 1);
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://example.com/0')),
      );
    });

    test('redirect without a Location header is MetadataUnavailable', () async {
      final fetcher = fetcherFor((_) => http.Response('', 302));
      expectUnavailable(await fetcher.fetch(Uri.parse('https://example.com/')));
    });

    test('redirect loop terminates', () async {
      final fetcher = fetcherFor(
        (_) => redirectResponse('https://example.com/loop'),
      );
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://example.com/loop')),
      );
    });
  });

  group('timeout', () {
    test('a client that never completes yields MetadataUnavailable', () async {
      final never = Completer<http.StreamedResponse>();
      final client = _NeverClient(never);
      final fetcher = HttpMetadataFetcher(
        client,
        resolver: publicResolver,
        timeout: const Duration(milliseconds: 100),
      );

      final stopwatch = Stopwatch()..start();
      final result = await fetcher.fetch(Uri.parse('https://example.com/'));
      stopwatch.stop();

      expectUnavailable(result);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('a body that stalls mid-stream times out', () async {
      final client = MockClient.streaming((request, body) async {
        final controller = StreamController<List<int>>();
        addTearDown(controller.close);
        controller.add(utf8.encode('<html><head><title>Slow'));
        return http.StreamedResponse(
          controller.stream,
          200,
          headers: {'content-type': 'text/html'},
        );
      });
      final fetcher = HttpMetadataFetcher(
        client,
        resolver: publicResolver,
        timeout: const Duration(milliseconds: 100),
      );
      expectUnavailable(await fetcher.fetch(Uri.parse('https://example.com/')));
    });

    test('the timeout bounds the whole fetch across fallthrough', () async {
      final client = _NeverClient(Completer<http.StreamedResponse>());
      final fetcher = HttpMetadataFetcher(
        client,
        resolver: publicResolver,
        timeout: const Duration(milliseconds: 150),
      );
      final stopwatch = Stopwatch()..start();
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://www.youtube.com/watch?v=x')),
      );
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });

  group('byte cap', () {
    test(
      'huge page: head data before the cap is kept, data after is not',
      () async {
        final fetcher = fetcherFor(
          (_) => htmlResponse(fixture('huge_page.html')),
        );
        final result = await fetcher.fetch(
          Uri.parse('https://example.com/huge'),
        );
        expect(result.valueOrNull!.title, 'Huge Page Title');
        expect(result.valueOrNull!.description, isNull);
      },
    );

    test('a larger cap lets the late description through', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('huge_page.html')),
        maxBytes: 2 * 1024 * 1024,
      );
      final result = await fetcher.fetch(Uri.parse('https://example.com/huge'));
      expect(result.valueOrNull!.description, 'Only visible past the byte cap');
    });

    test('stops reading the stream once the cap is reached', () async {
      var produced = 0;
      const chunkSize = 4096;
      final client = MockClient.streaming((request, body) async {
        Stream<List<int>> generate() async* {
          yield utf8.encode('<html><head><title>Endless</title>');
          for (var i = 0; i < 100000; i++) {
            produced += chunkSize;
            yield List<int>.filled(chunkSize, 0x20);
          }
        }

        return http.StreamedResponse(
          generate(),
          200,
          headers: {'content-type': 'text/html'},
        );
      });
      final fetcher = HttpMetadataFetcher(
        client,
        resolver: publicResolver,
        maxBytes: 16 * 1024,
      );
      final result = await fetcher.fetch(Uri.parse('https://example.com/'));

      expect(result.valueOrNull!.title, 'Endless');
      expect(produced, lessThanOrEqualTo(16 * 1024 + chunkSize));
    });
  });

  group('DNS safety', () {
    test(
      'a public-looking name resolving privately is never requested',
      () async {
        final fetcher = fetcherFor(
          (_) => htmlResponse(fixture('generic_article.html')),
          resolver: (h) => resolveTo({
            '127.0.0.1.nip.io': ['127.0.0.1'],
          }, h),
        );
        expectUnavailable(
          await fetcher.fetch(Uri.parse('https://127.0.0.1.nip.io/admin')),
        );
        expect(calls, isEmpty);
      },
    );

    test('a mixed public and private answer is refused', () async {
      final fetcher = fetcherFor(
        (_) => htmlResponse(fixture('generic_article.html')),
        resolver: (_) async => ['93.184.216.34', '192.168.1.10'],
      );
      expectUnavailable(
        await fetcher.fetch(Uri.parse('https://rebind.example.com/')),
      );
      expect(calls, isEmpty);
    });

    test('a redirect to a name resolving privately is not followed', () async {
      final fetcher = fetcherFor(
        (request) => request.url.host == 'example.com'
            ? redirectResponse('https://internal.attacker.test/x')
            : htmlResponse(fixture('generic_article.html')),
        resolver: (h) => resolveTo({
          'internal.attacker.test': ['10.0.0.7'],
        }, h),
      );
      expectUnavailable(await fetcher.fetch(Uri.parse('https://example.com/')));
      expect(calls.map((u) => u.host), ['example.com']);
    });

    test(
      'every reserved range is refused when a name resolves into it',
      () async {
        for (final address in [
          '224.0.0.1',
          '240.0.0.1',
          '255.255.255.255',
          '192.0.0.9',
          '198.18.0.1',
          '2001:db8::1',
          '64:ff9b::7f00:1',
          '2002:a00:1::',
          '::ffff:127.0.0.1',
          'ff02::1',
          'fe80::1',
        ]) {
          final fetcher = fetcherFor(
            (_) => htmlResponse(fixture('generic_article.html')),
            resolver: (_) async => [address],
          );
          expectUnavailable(
            await fetcher.fetch(Uri.parse('https://reserved.example.com/')),
          );
        }
        expect(calls, isEmpty);
      },
    );

    test('a resolver failure or hang yields MetadataUnavailable', () async {
      expectUnavailable(
        await fetcherFor(
          (_) => htmlResponse(fixture('generic_article.html')),
          resolver: (_) async => throw const SocketException('no dns'),
        ).fetch(Uri.parse('https://example.com/')),
      );
      expectUnavailable(
        await fetcherFor(
          (_) => htmlResponse(fixture('generic_article.html')),
          resolver: (_) => Completer<List<String>>().future,
          timeout: const Duration(milliseconds: 100),
        ).fetch(Uri.parse('https://example.com/')),
      );
      expect(calls, isEmpty);
    });
  });

  group('image URL safety', () {
    String page(String image) =>
        '<html><head><title>T</title>'
        '<meta property="og:image" content="$image"></head></html>';

    test('a literal private image URL is dropped, the rest is kept', () async {
      final result = await fetcherFor(
        (_) => htmlResponse(page('http://192.168.0.1/cam.jpg')),
      ).fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull, const Metadata(title: 'T'));
    });

    test('an image host resolving privately is dropped', () async {
      final result = await fetcherFor(
        (_) => htmlResponse(page('https://img.attacker.test/a.jpg')),
        resolver: (h) => resolveTo({
          'img.attacker.test': ['127.0.0.1'],
        }, h),
      ).fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull, const Metadata(title: 'T'));
    });

    test('a safe image is kept', () async {
      final result = await fetcherFor(
        (_) => htmlResponse(page('https://cdn.example.com/a.jpg')),
      ).fetch(Uri.parse('https://example.com/'));
      expect(result.valueOrNull!.imageUrl, 'https://cdn.example.com/a.jpg');
    });

    test(
      'a page whose only content was an unsafe image is unavailable',
      () async {
        final result = await fetcherFor(
          (_) => htmlResponse(
            '<html><head><meta property="og:image" '
            'content="http://localhost/x.png"></head></html>',
          ),
        ).fetch(Uri.parse('https://example.com/'));
        expectUnavailable(result);
      },
    );
  });

  test('never throws for unexpected failures', () async {
    final client = MockClient((_) async => throw StateError('unexpected'));
    final result = await HttpMetadataFetcher(
      client,
      resolver: publicResolver,
    ).fetch(Uri.parse('https://example.com/'));
    expectUnavailable(result);
  });
}

/// A client whose requests never complete.
class _NeverClient extends http.BaseClient {
  _NeverClient(this._never);

  final Completer<http.StreamedResponse> _never;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _never.future;
}
