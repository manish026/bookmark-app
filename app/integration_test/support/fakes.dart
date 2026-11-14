import 'dart:async';

import 'package:bookmark_app/share/share_intake.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// TEST-ONLY [ShareIntake]: the test pushes URLs as if they came from the
/// platform share sheet.
class FakeShareIntake implements ShareIntake {
  // Lives for the test; closed in [close].
  // ignore: close_sinks
  final StreamController<String> _controller =
      StreamController<String>.broadcast();

  /// Delivers [url] as a share received while the app is running.
  void push(String url) => _controller.add(url);

  @override
  Future<String?> getInitialShare() async => null;

  @override
  Stream<String> get onShare => _controller.stream;

  /// Closes the stream.
  Future<void> close() => _controller.close();
}

/// A canned web page served by [FakeWeb].
class CannedPage {
  /// Creates a page whose head carries Open Graph [title], [description]
  /// and [siteName]. No image, so the app never hotlinks a real URL.
  CannedPage({required this.title, this.description, this.siteName});

  /// og:title.
  final String title;

  /// og:description.
  final String? description;

  /// og:site_name.
  final String? siteName;

  /// When set, the response is held until it completes (to observe the
  /// `pending` state before metadata arrives).
  Completer<void>? gate;

  String get html =>
      '<!doctype html><html><head>'
      '<meta property="og:title" content="$title">'
      '${description == null ? '' : '<meta property="og:description" content="$description">'}'
      '${siteName == null ? '' : '<meta property="og:site_name" content="$siteName">'}'
      '<title>$title</title></head><body>body</body></html>';
}

/// The fake internet behind the real `HttpMetadataFetcher`: a [MockClient]
/// serving [pages] by exact URL and 404 for everything else. Records every
/// requested URL.
class FakeWeb {
  /// Pages by absolute URL (the bookmark's normalized URL).
  final Map<String, CannedPage> pages = {};

  /// Every URL requested, in order.
  final List<Uri> requests = [];

  /// The client handed to `HttpMetadataFetcher`.
  late final http.Client client = MockClient((request) async {
    requests.add(request.url);
    final page = pages[request.url.toString()];
    if (page == null) return http.Response('not found', 404);
    await page.gate?.future;
    return http.Response(
      page.html,
      200,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
  });
}
