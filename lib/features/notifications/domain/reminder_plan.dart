import '../../reading_progress/domain/reading_day.dart';
import '../../reading_progress/domain/reading_stats.dart';
import '../../reading_progress/presentation/progress_format.dart';

/// Which reminders the phone should hold. Pure: "now" is always passed in.

/// Daily reminders are scheduled this many days ahead. They are renewed every
/// time the app is used, so they stop by themselves if it no longer is.
const kReminderDaysAhead = 14;

/// When the "streak about to end" warning is shown.
const kStreakWarningHour = 20;

const kReminderFirstId = 100;
const kStreakId = 200;

class PlannedReminder {
  const PlannedReminder(this.id, this.at, this.title, this.body);
  final int id;
  final DateTime at;
  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is PlannedReminder &&
      other.id == id &&
      other.at == at &&
      other.title == title &&
      other.body == body;

  @override
  int get hashCode => Object.hash(id, at, title, body);

  @override
  String toString() => 'PlannedReminder($id, $at, $body)';
}

/// [reminderMinutes] is minutes after midnight, or null for no daily
/// reminder.
List<PlannedReminder> planReminders({
  required DateTime now,
  required List<ReadingDay> days,
  required int goalPages,
  required int? reminderMinutes,
  required bool streakWarning,
}) {
  final today = dayKey(now);
  final todayPages = days
      .where((d) => d.day == today)
      .fold(0, (sum, d) => sum + d.pagesRead);
  final plan = <PlannedReminder>[];

  if (reminderMinutes != null) {
    for (var i = 0; i < kReminderDaysAhead; i++) {
      // The local constructor keeps the wall-clock time across DST.
      final at = DateTime(
        now.year,
        now.month,
        now.day + i,
        reminderMinutes ~/ 60,
        reminderMinutes % 60,
      );
      if (!at.isAfter(now)) continue;
      if (i == 0 && todayPages >= goalPages) continue;
      plan.add(
        PlannedReminder(
          kReminderFirstId + i,
          at,
          'وِردك اليومي',
          'وِردك بانتظارك: ${pagesText(goalPages)}.',
        ),
      );
    }
  }

  if (streakWarning) {
    final streak = computeStreaks(days, today).current;
    if (streak > 0) {
      // Read today: the streak is next at risk tomorrow evening.
      final at = DateTime(
        now.year,
        now.month,
        now.day + (todayPages > 0 ? 1 : 0),
        kStreakWarningHour,
      );
      if (at.isAfter(now)) {
        plan.add(
          PlannedReminder(
            kStreakId,
            at,
            'حافظ على سلسلتك',
            'اقرأ صفحة لتستمر سلسلتك (${daysText(streak)}).',
          ),
        );
      }
    }
  }
  return plan;
}
