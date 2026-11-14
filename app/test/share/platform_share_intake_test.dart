import 'package:bookmark_app/share/share_intake.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const method = MethodChannel(PlatformShareIntake.methodChannelName);
  const events = MethodChannel(PlatformShareIntake.eventChannelName);

  tearDown(() {
    messenger
      ..setMockMethodCallHandler(method, null)
      ..setMockMethodCallHandler(events, null);
  });

  test('getInitialShare returns the URL from the method channel', () async {
    messenger.setMockMethodCallHandler(method, (call) async {
      expect(call.method, 'getInitialShare');
      return 'https://example.com/a';
    });
    expect(
      await PlatformShareIntake().getInitialShare(),
      'https://example.com/a',
    );
  });

  test('getInitialShare returns null when native has none', () async {
    messenger.setMockMethodCallHandler(method, (call) async => null);
    expect(await PlatformShareIntake().getInitialShare(), isNull);
  });

  test('getInitialShare is null on unsupported platforms', () async {
    // No handler registered: invokeMethod throws MissingPluginException.
    expect(await PlatformShareIntake().getInitialShare(), isNull);
  });

  test('getInitialShare is null on PlatformException', () async {
    messenger.setMockMethodCallHandler(method, (call) async {
      throw PlatformException(code: 'boom');
    });
    expect(await PlatformShareIntake().getInitialShare(), isNull);
  });

  test('onShare emits URLs pushed through the event channel', () async {
    messenger.setMockMethodCallHandler(events, (call) async => null);
    final received = <String>[];
    final sub = PlatformShareIntake().onShare.listen(received.add);
    await pumpEventQueue();

    Future<void> emit(Object? value) async {
      await messenger.handlePlatformMessage(
        PlatformShareIntake.eventChannelName,
        const StandardMethodCodec().encodeSuccessEnvelope(value),
        (_) {},
      );
    }

    await emit('https://example.com/1');
    await emit(42); // non-string ignored
    await emit('https://example.com/2');
    await pumpEventQueue();
    await sub.cancel();

    expect(received, ['https://example.com/1', 'https://example.com/2']);
  });

  test('onShare on unsupported platform completes without error', () async {
    // No handler: listen throws MissingPluginException, surfaced as an error
    // that the intake swallows.
    final received = <String>[];
    PlatformShareIntake().onShare.listen(
          received.add,
          onError: (Object e) => fail('unexpected error: $e'),
        );
    await pumpEventQueue();
    expect(received, isEmpty);
  });
}
