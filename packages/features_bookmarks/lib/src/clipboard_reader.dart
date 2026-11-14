import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract interface class ClipboardReader {
  /// The clipboard's plain text, or null when empty or unreadable.
  Future<String?> readText();
}

class SystemClipboardReader implements ClipboardReader {
  const SystemClipboardReader();

  @override
  Future<String?> readText() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text?.trim();
    } on Exception {
      return null;
    }
  }
}

final clipboardReaderProvider = Provider<ClipboardReader>(
  (ref) => const SystemClipboardReader(),
);

/// [text] when it is an http(s) URL, else null.
String? httpUrlOrNull(String? text) {
  final value = text?.trim();
  if (value == null || value.isEmpty) return null;
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasAuthority) return null;
  return uri.scheme == 'http' || uri.scheme == 'https' ? value : null;
}
