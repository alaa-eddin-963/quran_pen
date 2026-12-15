import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../domain/reminder_plan.dart';

/// The channel friend pushes arrive on; also named in AndroidManifest.xml and
/// functions/index.js.
const kFriendsChannel = AndroidNotificationChannel(
  'friends',
  'الأصدقاء',
  description: 'إتمام الأصدقاء لوِردهم وتذكيراتهم',
  importance: Importance.high,
);

abstract interface class LocalNotifications {
  /// Asks to show notifications (Android 13+) and prepares the friends
  /// channel. False when the reader refuses.
  Future<bool> requestPermission();

  /// Replaces every scheduled reminder with [plan].
  Future<void> schedule(List<PlannedReminder> plan);
}

class PluginLocalNotifications implements LocalNotifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_quran'),
    ),
  );

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return false;
    await android.createNotificationChannel(kFriendsChannel);
    return await android.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> schedule(List<PlannedReminder> plan) async {
    await _init();
    for (var i = 0; i < kReminderDaysAhead; i++) {
      await _plugin.cancel(id: kReminderFirstId + i);
    }
    await _plugin.cancel(id: kStreakId);
    for (final r in plan) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        // An absolute moment; the plan already applied the local time zone.
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'reminders',
            'تذكير الوِرد',
            channelDescription: 'التذكير اليومي وتنبيه السلسلة',
          ),
        ),
        // A reminder a few minutes late is fine and needs no extra
        // permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}

final localNotificationsProvider = Provider<LocalNotifications>(
  (ref) => PluginLocalNotifications(),
);
