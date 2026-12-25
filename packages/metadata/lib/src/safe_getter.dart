import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:metadata/src/host_check.dart';
import 'package:metadata/src/url_safety.dart';

/// A fetched response body after redirects.
final class FetchedPage {
  /// Creates a [FetchedPage].
  const FetchedPage({required this.url, required this.body, this.contentType});

  /// The final URL after following redirects.
  final Uri url;

  /// The decoded body, truncated at the byte cap.
  final String body;

  /// The `content-type` header, if any.
  final String? contentType;
}

const _redirectStatuses = {301, 302, 303, 307, 308};

/// Performs GET requests under the fetcher's safety rules: every hop must be a
/// safe URL, redirects are followed manually up to a limit, the body is capped
/// while streaming, and everything shares one deadline.
final class SafeGetter {
  /// Creates a [SafeGetter] whose requests must all finish by [deadline].
  SafeGetter({
    required this.client,
    required this.deadline,
    required this.maxBytes,
    required this.maxRedirects,
    required this.userAgent,
    required this.resolver,
    this.resolveTimeout = const Duration(seconds: 3),
  });

  /// The underlying client.
  final http.Client client;

  /// Absolute time after which every request is abandoned.
  final DateTime deadline;

  /// Max body bytes read per response.
  final int maxBytes;

  /// Max redirects followed per request.
  final int maxRedirects;

  /// Value of the `User-Agent` header.
  final String userAgent;

  /// Resolves host names for the per-hop safety check.
  final HostResolver resolver;

  /// Time budget for one name resolution.
  final Duration resolveTimeout;

  /// Whether [url] may be contacted or referenced: a safe URL whose host (if a
  /// name) resolves only to public addresses. False on any lookup failure.
  ///
  /// This is a pre-check. The connection itself is pinned to a verified
  /// address only when [client] comes from `createSafeHttpClient`; with any
  /// other client a rebinding answer between this check and the connect
  /// remains possible.
  Future<bool> allows(Uri url) async {
    if (!isSafeUrl(url)) return false;
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) return false;
    try {
      await resolvePublic(
        url.host,
        resolver,
        timeout: remaining < resolveTimeout ? remaining : resolveTimeout,
      );
      return true;
    } on Object {
      return false;
    }
  }

  /// GETs [url]. Returns null when blocked, not 2xx, too many redirects or
  /// out of time.
  Future<FetchedPage?> get(Uri url, {String accept = _htmlAccept}) async {
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) return null;
    try {
      return await _follow(url, accept).timeout(remaining);
    } on TimeoutException {
      return null;
    }
  }

  Future<FetchedPage?> _follow(Uri start, String accept) async {
    var current = start;
    for (var redirects = 0; ; redirects++) {
      if (!await allows(current)) return null;
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers.addAll({
          'user-agent': _userAgentFor(current.host),
          'accept': accept,
          'accept-language': 'en-US,en;q=0.9',
        });
      final response = await client.send(request);

      if (_redirectStatuses.contains(response.statusCode)) {
        await response.stream.listen(null).cancel();
        final location = response.headers['location'];
        if (location == null || redirects >= maxRedirects) return null;
        current = current.resolve(location);
        continue;
      }
      if (response.statusCode < 200 || response.statusCode > 299) {
        await response.stream.listen(null).cancel();
        return null;
      }
      return FetchedPage(
        url: current,
        body: utf8.decode(
          await _readCapped(response.stream),
          allowMalformed: true,
        ),
        contentType: response.headers['content-type'],
      );
    }
  }

  /// Wikipedia limits clients that pose as a browser (HTTP 429) and serves
  /// ones that say what they are.
  String _userAgentFor(String host) =>
      host == 'wikipedia.org' || host.endsWith('.wikipedia.org')
      ? 'BookmarksApp/1.0 (link preview)'
      : userAgent;

  Future<Uint8List> _readCapped(Stream<List<int>> stream) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      final room = maxBytes - builder.length;
      if (chunk.length >= room) {
        builder.add(chunk.sublist(0, room));
        break; // leaving the loop cancels the stream subscription
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}

const _htmlAccept =
    'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8';
