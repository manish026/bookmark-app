import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The bookmark id (and Firestore document id): SHA-256 hex of
/// [normalizedUrl]. Identical normalised URLs always dedupe to one id.
String bookmarkIdFor(String normalizedUrl) =>
    sha256.convert(utf8.encode(normalizedUrl)).toString();
