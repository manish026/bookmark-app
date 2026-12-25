import 'package:bookmark_app/bootstrap.dart';
import 'package:bookmark_app/config/app_config.dart';
import 'package:bookmark_app/digest/digest_job.dart';
import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/digest/digest_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

const _taskName = 'daily-digest';
const _notificationId = 1;

/// Runs in the background, without the app's screens.
@pragma('vm:entry-point')
void digestCallback() {
  Workmanager().executeTask((_, input) async {
    if (input case {'day': final String day, 'due': final int due}
        when !digestIsLate(
          DateTime.fromMillisecondsSinceEpoch(due),
          DateTime.now(),
        )) {
      await runDigestJob(
        day,
        store: const DigestStore(),
        writer: digestWriterFor(const AppConfig.fromEnvironment()),
        platform: AndroidDigestPlatform(),
      );
    }
    // Never late: the alarm has shown a notification by then, and tapping it
    // makes the digest.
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

  static NotificationDetails _style(List<String> lines) => NotificationDetails(
    android: AndroidNotificationDetails(
      _details.channelId,
      _details.channelName,
      channelDescription: _details.channelDescription,
      styleInformation: BigTextStyleInformation(lines.join('\n')),
    ),
  );

  @override
  Future<void> schedule(
    String day,
    DateTime due, {
    required String title,
    required List<String> lines,
  }) async {
    await _init();
    await _plugin.zonedSchedule(
      id: _notificationId,
      title: title,
      body: lines.first,
      scheduledDate: tz.TZDateTime.from(due.add(digestGrace), tz.UTC),
      notificationDetails: _style(lines),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    await Workmanager().registerOneOffTask(
      '$_taskName-$day',
      _taskName,
      inputData: {'day': day, 'due': due.millisecondsSinceEpoch},
      initialDelay: due.difference(DateTime.now()),
      existingWorkPolicy: ExistingWorkPolicy.replace,
    );
  }

  /// Drops the alarm only while it is pending; a notification already shown
  /// stays.
  @override
  Future<void> cancel(String day) async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
    await Workmanager().cancelByUniqueName('$_taskName-$day');
  }

  @override
  Future<void> show({
    required String title,
    required List<String> lines,
  }) async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
    await _plugin.show(
      id: _notificationId,
      title: title,
      body: lines.first,
      notificationDetails: _style(lines),
    );
  }
}
