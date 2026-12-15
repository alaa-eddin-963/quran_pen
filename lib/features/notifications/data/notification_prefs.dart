import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/data/app_settings.dart';

/// Address of the Cloudflare Worker in `push-server/` that sends friend
/// notifications, e.g. 'https://quran-pen-push.NAME.workers.dev'. While it is
/// empty their switches are hidden and no device is registered.
const kPushServerUrl = 'https://quran-pen-push.alaaeddin785.workers.dev';

final pushServerUrlProvider = Provider<String>((ref) => kPushServerUrl);

final friendPushReadyProvider = Provider<bool>(
  (ref) => ref.watch(pushServerUrlProvider).isNotEmpty,
);

/// Which notifications the reader asked for. Everything is off until they
/// turn it on. Times are minutes after midnight.
class NotificationPrefs {
  const NotificationPrefs({
    this.reminder = false,
    this.reminderMinutes = 18 * 60,
    this.streak = false,
    this.friendFinished = false,
    this.nudges = false,
    this.quiet = true,
    this.quietFrom = 22 * 60,
    this.quietTo = 7 * 60,
  });

  final bool reminder;
  final int reminderMinutes;
  final bool streak;
  final bool friendFinished;
  final bool nudges;

  /// No friend notifications between [quietFrom] and [quietTo].
  final bool quiet;
  final int quietFrom;
  final int quietTo;

  bool get anyLocal => reminder || streak;
  bool get anyPush => friendFinished || nudges;

  NotificationPrefs copyWith({
    bool? reminder,
    int? reminderMinutes,
    bool? streak,
    bool? friendFinished,
    bool? nudges,
    bool? quiet,
    int? quietFrom,
    int? quietTo,
  }) => NotificationPrefs(
    reminder: reminder ?? this.reminder,
    reminderMinutes: reminderMinutes ?? this.reminderMinutes,
    streak: streak ?? this.streak,
    friendFinished: friendFinished ?? this.friendFinished,
    nudges: nudges ?? this.nudges,
    quiet: quiet ?? this.quiet,
    quietFrom: quietFrom ?? this.quietFrom,
    quietTo: quietTo ?? this.quietTo,
  );
}

final notificationPrefsProvider =
    NotifierProvider<NotificationPrefsNotifier, NotificationPrefs>(
      NotificationPrefsNotifier.new,
    );

class NotificationPrefsNotifier extends Notifier<NotificationPrefs> {
  @override
  NotificationPrefs build() {
    final p = ref.read(sharedPrefsProvider);
    const d = NotificationPrefs();
    return NotificationPrefs(
      reminder: p.getBool('notify.reminder') ?? d.reminder,
      reminderMinutes: p.getInt('notify.reminderAt') ?? d.reminderMinutes,
      streak: p.getBool('notify.streak') ?? d.streak,
      friendFinished: p.getBool('notify.finished') ?? d.friendFinished,
      nudges: p.getBool('notify.nudges') ?? d.nudges,
      quiet: p.getBool('notify.quiet') ?? d.quiet,
      quietFrom: p.getInt('notify.quietFrom') ?? d.quietFrom,
      quietTo: p.getInt('notify.quietTo') ?? d.quietTo,
    );
  }

  void update(NotificationPrefs next) {
    final p = ref.read(sharedPrefsProvider);
    p.setBool('notify.reminder', next.reminder);
    p.setInt('notify.reminderAt', next.reminderMinutes);
    p.setBool('notify.streak', next.streak);
    p.setBool('notify.finished', next.friendFinished);
    p.setBool('notify.nudges', next.nudges);
    p.setBool('notify.quiet', next.quiet);
    p.setInt('notify.quietFrom', next.quietFrom);
    p.setInt('notify.quietTo', next.quietTo);
    state = next;
  }
}
