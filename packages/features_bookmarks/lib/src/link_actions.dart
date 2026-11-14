import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Hands a link to the system share sheet.
abstract interface class LinkSharer {
  /// Shares [url]. [origin] anchors the sheet on tablets.
  Future<void> share(Uri url, {String? subject, Rect? origin});
}

/// [LinkSharer] backed by `share_plus`.
class SystemLinkSharer implements LinkSharer {
  /// Creates the sharer.
  const SystemLinkSharer();

  @override
  Future<void> share(Uri url, {String? subject, Rect? origin}) async {
    await SharePlus.instance.share(
      ShareParams(
        text: url.toString(),
        subject: subject,
        sharePositionOrigin: origin,
      ),
    );
  }
}

/// Replaceable so tests never open the platform sheet.
final linkSharerProvider = Provider<LinkSharer>(
  (ref) => const SystemLinkSharer(),
);

/// Writes plain text to the clipboard.
abstract interface class ClipboardWriter {
  /// Puts [text] on the clipboard.
  Future<void> writeText(String text);
}

/// [ClipboardWriter] backed by [Clipboard].
class SystemClipboardWriter implements ClipboardWriter {
  /// Creates the writer.
  const SystemClipboardWriter();

  @override
  Future<void> writeText(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}

/// Replaceable so tests never touch the platform clipboard.
final clipboardWriterProvider = Provider<ClipboardWriter>(
  (ref) => const SystemClipboardWriter(),
);
