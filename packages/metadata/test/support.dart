import 'dart:io';

import 'package:http/http.dart' as http;

/// Reads a fixture file from `test/fixtures`.
String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

/// An HTML response with a realistic content type.
http.Response htmlResponse(String body, {int status = 200}) => http.Response(
  body,
  status,
  headers: {'content-type': 'text/html; charset=utf-8'},
);

/// A JSON response with a realistic content type.
http.Response jsonResponse(String body, {int status = 200}) => http.Response(
  body,
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// A redirect response to [location].
http.Response redirectResponse(String location, {int status = 302}) =>
    http.Response('', status, headers: {'location': location});

/// A resolver that answers every name with a public address, so tests never
/// touch DNS.
Future<List<String>> publicResolver(String host) async => ['93.184.216.34'];
