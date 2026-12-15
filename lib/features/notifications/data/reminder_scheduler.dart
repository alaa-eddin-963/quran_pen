import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../reading_progress/data/reading_providers.dart';
import '../../settings/data/app_settings.dart';
import '../domain/reminder_plan.dart';
import 'local_notifications.dart';
import 'notification_prefs.dart';

/// The clock reminders are planned against (replaced in tests).
final reminderClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Keeps the phone's scheduled reminders in step with the settings and with
/// what has been read. Must be *listened to* (main uses `ref.listenManual`).
final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) {
  final s = ReminderScheduler(ref);
  ref.listen(notificationPrefsProvider, (_, _) => s.schedule());
  ref.listen(readingDaysProvider, (_, _) => s.schedule());
  ref.listen(dailyGoalPagesProvider, (_, _) => s.schedule());
  ref.listen(todayProvider, (_, _) => s.schedule());
  ref.onDispose(s.dispose);
  s.schedule();
  return s;
});

class ReminderScheduler {
  ReminderScheduler(this._ref);
  final Ref _ref;

  static const delay = Duration(seconds: 2);

  /// Set while reminders are scheduled, so that turning them off cancels
  /// them even after a restart.
  static const _scheduledKey = 'notify.scheduled';

  Timer? _timer;
  List<PlannedReminder>? _applied;
  Future<void> _chain = Future.value();

  /// Nothing asked for and nothing left to cancel: leave the plugin alone.
  bool get _idle =>
      !_ref.read(notificationPrefsProvider).anyLocal &&
      !(_ref.read(sharedPrefsProvider).getBool(_scheduledKey) ?? false);

  void schedule() {
    _timer?.cancel();
    if (_idle) return;
    _timer = Timer(delay, apply);
  }

  /// Leaving the app: write now rather than wait.
  void flush() {
    if (_timer?.isActive ?? false) apply();
  }

  Future<void> apply() {
    _timer?.cancel();
    return _chain = _chain.then((_) => _apply());
  }

  Future<void> _apply() async {
    if (_idle) return;
    final prefs = _ref.read(notificationPrefsProvider);
    final days = _ref.read(readingDaysProvider).value;
    // Not loaded yet; a later change reschedules.
    if (days == null && prefs.anyLocal) return;
    final plan = planReminders(
      now: _ref.read(reminderClockProvider)(),
      days: days ?? const [],
      goalPages: _ref.read(dailyGoalPagesProvider),
      reminderMinutes: prefs.reminder ? prefs.reminderMinutes : null,
      streakWarning: prefs.streak,
    );
    if (listEquals(plan, _applied)) return;
    try {
      await _ref.read(localNotificationsProvider).schedule(plan);
      _applied = plan;
      await _ref
          .read(sharedPrefsProvider)
          .setBool(_scheduledKey, plan.isNotEmpty);
    } on Object catch (e) {
      debugPrint('Reminders not scheduled: $e');
    }
  }

  void dispose() => _timer?.cancel();
}
