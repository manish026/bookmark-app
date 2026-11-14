import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Source of URLs shared into the app from the platform share sheet.
abstract interface class ShareIntake {
  /// URL that launched the app, consumed once; null if none.
  Future<String?> getInitialShare();

  /// URLs shared while the app is already running.
  Stream<String> get onShare;
}

/// [ShareIntake] over the Android `MainActivity` method/event channels.
///
/// On platforms without the native side (web, desktop, iOS) it yields no
/// shares.
class PlatformShareIntake implements ShareIntake {
  PlatformShareIntake({
    MethodChannel method = const MethodChannel(methodChannelName),
    EventChannel events = const EventChannel(eventChannelName),
  })  : _method = method,
        _events = events;

  static const methodChannelName = 'dev.bookmarkinbox.app/share';
  static const eventChannelName = 'dev.bookmarkinbox.app/share/events';

  final MethodChannel _method;
  final EventChannel _events;

  @override
  Future<String?> getInitialShare() async {
    if (kIsWeb) return null;
    try {
      return await _method.invokeMethod<String>('getInitialShare');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Stream<String> get onShare {
    if (kIsWeb) return const Stream<String>.empty();
    return _events.receiveBroadcastStream().transform(
          StreamTransformer<dynamic, String>.fromHandlers(
            handleData: (dynamic data, EventSink<String> sink) {
              if (data is String) sink.add(data);
            },
            handleError: (Object error, StackTrace _, EventSink<String> sink) {
              // MissingPluginException / PlatformException: no shares to report.
            },
          ),
        );
  }
}
