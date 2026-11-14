import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

abstract interface class UrlOpener {
  /// Opens [url] outside the app. Returns whether it was launched.
  Future<bool> open(Uri url);
}

class UrlLauncherOpener implements UrlOpener {
  const UrlLauncherOpener();

  @override
  Future<bool> open(Uri url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }
}

final urlOpenerProvider = Provider<UrlOpener>(
  (ref) => const UrlLauncherOpener(),
);
