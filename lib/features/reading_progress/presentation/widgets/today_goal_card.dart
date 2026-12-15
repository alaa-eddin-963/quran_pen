import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/reading_providers.dart';
import '../../domain/reading_stats.dart';
import '../progress_format.dart';
import '../progress_screen.dart';
import 'progress_widgets.dart';

/// Home-screen summary of today's reading; opens the dashboard.
class TodayGoalCard extends ConsumerWidget {
  const TodayGoalCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(readingDaysProvider).value ?? const [];
    final today = ref.watch(todayProvider);
    final goal = ref.watch(dailyGoalPagesProvider);
    final read = indexDays(days)[today]?.pagesRead ?? 0;
    final streak = computeStreaks(days, today).current;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const ProgressScreen())),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              ProgressRing(
                value: goal == 0 ? 0 : read / goal,
                size: 64,
                stroke: 6,
                child: Text('$read', style: text.titleMedium),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('وِرد اليوم', style: text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      read >= goal
                          ? 'تمّ بحمد الله • $read من $goal'
                          : '$read من $goal صفحات',
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (streak > 0) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${daysText(streak)} متتالية',
                        style: text.bodySmall?.copyWith(color: AppColors.gold),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_left, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
