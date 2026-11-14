import 'dart:convert';

import 'package:http/http.dart' as http;

/// Talks to the Firebase Auth and Firestore emulators over their REST APIs.
///
/// Used for setup (clearing data, creating users), for assertions on what
/// actually reached the server, and to act as other clients (the iOS share
/// extension, another user).
class EmulatorRest {
  /// Creates a client for the emulators on [host].
  EmulatorRest({
    required this.host,
    required this.projectId,
    this.authPort = 9099,
    this.firestorePort = 8080,
    required this.apiKey,
  });

  /// Emulator host as seen from the device (10.0.2.2 on Android emulators).
  final String host;

  /// Firebase project id; must be a `demo-*` project.
  final String projectId;

  /// Auth emulator port.
  final int authPort;

  /// Firestore emulator port.
  final int firestorePort;

  /// API key passed to the Auth emulator.
  final String apiKey;

  final http.Client _client = http.Client();

  /// Firestore resource name of the database root.
  String get documentsRoot =>
      'projects/$projectId/databases/(default)/documents';

  Uri _firestore(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: host,
    port: firestorePort,
    path: path,
    queryParameters: query,
  );

  Uri _auth(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: host,
    port: authPort,
    path: path,
    queryParameters: query,
  );

  /// Admin header: the Firestore emulator skips security rules for it.
  static const _owner = {'Authorization': 'Bearer owner'};

  static Map<String, String> _bearer(String token) => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  /// Deletes every Firestore document and every Auth account.
  Future<void> clearAll() async {
    final firestore = await _client.delete(
      _firestore('/emulator/v1/$documentsRoot'),
    );
    _expectOk(firestore, 'clear Firestore emulator');
    final auth = await _client.delete(
      _auth('/emulator/v1/projects/$projectId/accounts'),
    );
    _expectOk(auth, 'clear Auth emulator');
  }

  /// Creates an email/password account and returns its uid and ID token.
  Future<({String uid, String idToken})> signUp(
    String email,
    String password,
  ) async {
    final response = await _client.post(
      _auth('/identitytoolkit.googleapis.com/v1/accounts:signUp', {
        'key': apiKey,
      }),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email,
        'password': password,
        'returnSecureToken': true,
      }),
    );
    _expectOk(response, 'sign up $email');
    final body = jsonDecode(response.body) as Map<String, Object?>;
    return (
      uid: body['localId']! as String,
      idToken: body['idToken']! as String,
    );
  }

  /// Number of bookmark documents across all users (rules bypassed).
  Future<int> countAllBookmarks() async {
    final response = await _client.post(
      _firestore('/v1/$documentsRoot:runQuery'),
      headers: {..._owner, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'structuredQuery': {
          'from': [
            {'collectionId': 'bookmarks', 'allDescendants': true},
          ],
        },
      }),
    );
    _expectOk(response, 'count bookmarks');
    final rows = jsonDecode(response.body) as List<Object?>;
    return rows
        .whereType<Map<String, Object?>>()
        .where((row) => row['document'] != null)
        .length;
  }

  /// Bookmark documents of [uid] keyed by document id, decoded to plain
  /// values (rules bypassed).
  Future<Map<String, Map<String, Object?>>> bookmarksOf(String uid) async {
    final response = await _client.get(
      _firestore('/v1/$documentsRoot/users/$uid/bookmarks', {
        'pageSize': '300',
      }),
      headers: _owner,
    );
    _expectOk(response, 'list bookmarks of $uid');
    final body = jsonDecode(response.body) as Map<String, Object?>;
    final docs = (body['documents'] as List<Object?>?) ?? const [];
    return {
      for (final doc in docs.cast<Map<String, Object?>>())
        (doc['name']! as String).split('/').last: decodeFields(
          doc['fields'] as Map<String, Object?>? ?? const {},
        ),
    };
  }

  /// One bookmark document of [uid], or null if it does not exist (rules
  /// bypassed).
  Future<Map<String, Object?>?> bookmark(String uid, String id) async {
    final response = await _client.get(
      _firestore('/v1/$documentsRoot/users/$uid/bookmarks/$id'),
      headers: _owner,
    );
    if (response.statusCode == 404) return null;
    _expectOk(response, 'get bookmark $id of $uid');
    final body = jsonDecode(response.body) as Map<String, Object?>;
    return decodeFields(body['fields'] as Map<String, Object?>? ?? const {});
  }

  /// Sends a `documents:commit` request [body] authenticated as [idToken],
  /// exactly as the iOS/macOS share extension does.
  Future<http.Response> commit(String body, String idToken) => _client.post(
    _firestore('/v1/$documentsRoot:commit'),
    headers: _bearer(idToken),
    body: body,
  );

  /// GETs `users/{ownerUid}/bookmarks[/docId]` authenticated as [idToken],
  /// with security rules applied.
  Future<http.Response> readAs(
    String idToken,
    String ownerUid, {
    String? docId,
  }) => _client.get(
    _firestore(
      '/v1/$documentsRoot/users/$ownerUid/bookmarks'
      '${docId == null ? '' : '/$docId'}',
    ),
    headers: _bearer(idToken),
  );

  /// Decodes a Firestore REST `fields` map into Dart values. Timestamps stay
  /// RFC 3339 strings; integers become [int]; arrays become [List].
  static Map<String, Object?> decodeFields(Map<String, Object?> fields) => {
    for (final MapEntry(:key, :value) in fields.entries)
      key: _decodeValue(value! as Map<String, Object?>),
  };

  static Object? _decodeValue(Map<String, Object?> v) {
    if (v.containsKey('stringValue')) return v['stringValue'];
    if (v.containsKey('integerValue')) {
      return int.parse(v['integerValue']! as String);
    }
    if (v.containsKey('timestampValue')) {
      return TimestampString(v['timestampValue']! as String);
    }
    if (v.containsKey('booleanValue')) return v['booleanValue'];
    if (v.containsKey('doubleValue')) return v['doubleValue'];
    if (v.containsKey('nullValue')) return null;
    if (v['arrayValue'] case final Map<String, Object?> array) {
      final values = (array['values'] as List<Object?>?) ?? const [];
      return [for (final e in values) _decodeValue(e! as Map<String, Object?>)];
    }
    return v;
  }

  void _expectOk(http.Response response, String what) {
    if (response.statusCode < 200 || response.statusCode > 299) {
      throw StateError(
        'Emulator call failed ($what): ${response.statusCode} '
        '${response.body}',
      );
    }
  }

  /// Closes the HTTP client.
  void close() => _client.close();
}

/// A Firestore REST `timestampValue`, kept distinct from plain strings.
final class TimestampString {
  /// Wraps [value].
  const TimestampString(this.value);

  /// RFC 3339 text as returned by the emulator.
  final String value;

  /// Parsed instant (UTC).
  DateTime get dateTime => DateTime.parse(value).toUtc();

  @override
  bool operator ==(Object other) =>
      other is TimestampString && other.dateTime == dateTime;

  @override
  int get hashCode => dateTime.hashCode;

  @override
  String toString() => value;
}
