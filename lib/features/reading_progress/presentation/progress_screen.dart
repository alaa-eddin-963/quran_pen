import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../friends/presentation/friends_button.dart';
import '../../settings/data/app_settings.dart';
import '../data/reading_providers.dart';
import '../domain/reading_day.dart';
import '../domain/reading_stats.dart';
import 'goal_sheet.dart';
import 'history_screen.dart';
import 'progress_format.dart';
import 'reports_screen.dart';
import 'widgets/goal_reached_pill.dart';
import 'widgets/progress_widgets.dart';
import 'widgets/reading_calendar.dart';

/// Today's reading at a glance: goal ring, streak, totals and the month.
class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final daysAsync = ref.watch(readingDaysProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('وِردي اليومي'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ReportsScreen()),
            ),
            icon: const Icon(Icons.insights_outlined),
            label: const Text('التقارير'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
            ),
            icon: const Icon(Icons.history),
            label: const Text('السجل'),
          ),
          const FriendsButton(),
          const SizedBox(width: 8),
        ],
      ),
      body: daysAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('تعذّر تحميل السجل: $e')),
        data: (days) => _Dashboard(days: days),
      ),
    );
  }
}

class _Dashboard extends ConsumerWidget {
  const _Dashboard({required this.days});
  final List<ReadingDay> days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final goal = ref.watch(dailyGoalPagesProvider);
    final settings = ref.watch(settingsProvider);
    final byDay = indexDays(days);
    final todayRec = byDay[today];
    final read = todayRec?.pagesRead ?? 0;
    final streaks = computeStreaks(days, today);
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final now = dayDate(today);

    final todayCard = _TodayCard(
      read: read,
      goal: goal,
      seconds: todayRec?.readingSeconds ?? 0,
      goalLabel: settings.goalUnit == GoalUnit.juz
          ? (settings.goalAmount == 1
                ? 'جزء يومياً'
                : '${settings.goalAmount} أجزاء يومياً')
          : '${pagesText(settings.goalAmount)} يومياً',
    );

    final stats = StatGrid(
      children: [
        StatTile(
          icon: Icons.local_florist_outlined,
          label: 'الأيام المتتالية',
          value: '${streaks.current}',
          caption: streaks.current == 0
              ? 'ابدأ اليوم بصفحة'
              : 'أطول سلسلة: ${daysText(streaks.longest)}',
        ),
        StatTile(
          icon: Icons.menu_book_outlined,
          label: 'مجموع الصفحات',
          value: '${streaks.totalPages}',
          caption: 'منذ البداية',
        ),
        StatTile(
          icon: Icons.event_available_outlined,
          label: 'أيام القراءة',
          value: '${streaks.activeDays}',
          caption: durationText(streaks.totalSeconds),
        ),
      ],
    );

    final calendar = Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(monthTitle(now.year, now.month)),
            ReadingCalendar(
              year: now.year,
              month: now.month,
              byDay: byDay,
              today: today,
              onDayTap: (d) => showDayDetails(context, ref, d),
            ),
          ],
        ),
      ),
    );

    final content = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 400, child: todayCard),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  children: [stats, const SizedBox(height: 16), calendar],
                ),
              ),
            ],
          )
        : Column(
            children: [
              todayCard,
              const SizedBox(height: 16),
              stats,
              const SizedBox(height: 16),
              calendar,
            ],
          );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: content,
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.read,
    required this.goal,
    required this.seconds,
    required this.goalLabel,
  });

  final int read, goal, seconds;
  final String goalLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final done = read >= goal;
    final remaining = (goal - read).clamp(0, goal);
    final progress = goal == 0 ? 0.0 : read / goal;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          children: [
            Text('اليوم', style: text.titleMedium),
            const SizedBox(height: 16),
            ProgressRing(
              value: progress,
              size: 220,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$read',
                    style: text.displayMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'من $goal',
                    style: text.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    percentText(progress.clamp(0.0, 1.0)),
                    style: text.labelLarge?.copyWith(color: AppColors.gold),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: done
                  ? const GoalReachedPill(key: ValueKey('done'))
                  : Text(
                      key: const ValueKey('todo'),
                      read == 0
                          ? 'لم تبدأ بعد — صفحة واحدة بداية طيبة'
                          : 'بقي ${pagesText(remaining)} لإتمام وِرد اليوم',
                      textAlign: TextAlign.center,
                      style: text.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MiniStat(label: 'الهدف', value: goalLabel),
                ),
                Expanded(
                  child: _MiniStat(
                    label: 'المتبقي',
                    value: pagesText(remaining),
                  ),
                ),
                Expanded(
                  child: _MiniStat(
                    label: 'مدة القراءة',
                    value: durationText(seconds),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (context) => OutlinedButton.icon(
                onPressed: () => showGoalSheet(context),
                icon: const Icon(Icons.tune),
                label: const Text('تعديل الهدف'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(
          label,
          style: text.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Text(value, style: text.titleSmall, textAlign: TextAlign.center),
      ],
    );
  }
}
