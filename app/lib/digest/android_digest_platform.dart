import 'package:bookmark_app/bootstrap.dart';
import 'package:bookmark_app/config/app_config.dart';
import 'package:bookmark_app/digest/digest_job.dart';
import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/digest/digest_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

const _taskName = 'daily-digest';

/// Runs in the background, without the app's screens.
@pragma('vm:entry-point')
void digestCallback() {
  Workmanager().executeTask((_, input) async {
    final day = input?['day'];
    if (day is String) {
      await runDigestJob(
        day,
        store: const DigestStore(),
        writer: digestWriterFor(const AppConfig.fromEnvironment()),
        platform: AndroidDigestPlatform(),
      );
    }
    // Never retried: a digest hours late would be a nuisance.
    return true;
  });
}

/// [DigestPlatform] on WorkManager and Android notifications.
class AndroidDigestPlatform implements DigestPlatform {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static final _opened = ValueNotifier(false);
  static Future<void>? _ready;

  static const _details = AndroidNotificationDetails(
    'daily_digest',
    'Daily topics',
    channelDescription: "Each evening, the day's saved links by topic",
  );

  @override
  ValueNotifier<bool> get opened => _opened;

  /// Once per isolate: a second call would replace the tap handler.
  Future<void> _init() => _ready ??= _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_notification'),
    ),
    onDidReceiveNotificationResponse: (_) => _opened.value = true,
  );

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> start() async {
    await _init();
    await Workmanager().initialize(digestCallback);
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) _opened.value = true;
  }

  @override
  Future<bool> allowNotifications() async {
    await _init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> schedule(String day, DateTime due) =>
      Workmanager().registerOneOffTask(
        '$_taskName-$day',
        _taskName,
        inputData: {'day': day},
        initialDelay: due.difference(DateTime.now()),
        existingWorkPolicy: ExistingWorkPolicy.replace,
      );

  @override
  Future<void> cancel(String day) =>
      Workmanager().cancelByUniqueName('$_taskName-$day');

  @override
  Future<void> show({
    required String title,
    required List<String> lines,
  }) async {
    await _init();
    await _plugin.show(
      id: 1,
      title: title,
      body: lines.first,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _details.channelId,
          _details.channelName,
          channelDescription: _details.channelDescription,
          styleInformation: BigTextStyleInformation(lines.join('\n')),
        ),
      ),
    );
  }
}
