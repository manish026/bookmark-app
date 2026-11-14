import 'dart:async';

import 'package:bookmark_app/share/share_intake.dart';

/// Wires a [ShareIntake] to a handler, ignoring blanks and the same URL
/// delivered again within [dedupeWindow].
class ShareRouter {
  ShareRouter({
    required ShareIntake intake,
    required Future<void> Function(String url) onUrl,
    DateTime Function() now = DateTime.now,
    this.dedupeWindow = const Duration(seconds: 2),
  }) : _intake = intake,
       _onUrl = onUrl,
       _now = now;

  final ShareIntake _intake;
  final Future<void> Function(String url) _onUrl;
  final DateTime Function() _now;
  final Duration dedupeWindow;

  final Map<String, DateTime> _recent = {};
  // Cancelled in dispose().
  // ignore: cancel_subscriptions
  StreamSubscription<String>? _subscription;

  /// Delivers the initial share (if any), then subscribes to later ones.
  Future<void> start() async {
    if (_subscription != null) return;
    _subscription = _intake.onShare.listen(
      _handle,
    ); // ignore: cancel_subscriptions
    final initial = await _intake.getInitialShare();
    if (initial != null) await _handle(initial);
  }

  Future<void> dispose() async {
    final sub = _subscription;
    _subscription = null;
    await sub?.cancel();
  }

  Future<void> _handle(String raw) async {
    final url = raw.trim();
    if (url.isEmpty) return;
    final now = _now();
    _recent.removeWhere((_, t) => now.difference(t) >= dedupeWindow);
    if (_recent.containsKey(url)) return;
    _recent[url] = now;
    await _onUrl(url);
  }
}
