import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/reading_providers.dart';
import '../domain/reading_day.dart';
import '../domain/reading_stats.dart';
import 'history_screen.dart';
import 'progress_format.dart';
import 'widgets/pages_bar_chart.dart';
import 'widgets/progress_widgets.dart';
import 'widgets/reading_calendar.dart';

enum _Period { daily, weekly, monthly }

/// Daily / weekly / monthly reports, all computed from stored records.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  _Period _period = _Period.weekly;
  late int _year, _month;

  @override
  void initState() {
    super.initState();
    final t = dayDate(ref.read(todayProvider));
    _year = t.year;
    _month = t.month;
  }

  @override
  Widget build(BuildContext context) {
    final days = ref.watch(readingDaysProvider).value ?? const <ReadingDay>[];
    final today = ref.watch(todayProvider);
    final goal = ref.watch(dailyGoalPagesProvider);

    final body = switch (_period) {
      _Period.daily => _daily(context, days, today, goal),
      _Period.weekly => _weekly(context, days, today, goal),
      _Period.monthly => _monthly(context, days, today, goal),
    };

    return Scaffold(
      appBar: AppBar(title: const Text('تقارير القراءة')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: SegmentedButton<_Period>(
                    segments: const [
                      ButtonSegment(value: _Period.daily, label: Text('اليوم')),
                      ButtonSegment(
                        value: _Period.weekly,
                        label: Text('الأسبوع'),
                      ),
                      ButtonSegment(
                        value: _Period.monthly,
                        label: Text('الشهر'),
                      ),
                    ],
                    selected: {_period},
                    onSelectionChanged: (s) =>
                        setState(() => _period = s.first),
                  ),
                ),
                const SizedBox(height: 24),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: KeyedSubtree(key: ValueKey(_period), child: body),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _daily(
    BuildContext context,
    List<ReadingDay> days,
    String today,
    int goal,
  ) {
    final rec = indexDays(days)[today];
    final read = rec?.pagesRead ?? 0;
    final g = rec?.goalPages ?? goal;
    final pct = g == 0 ? 0.0 : (read / g).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ProgressRing(
            value: pct,
            size: 180,
            child: Text(
              percentText(pct),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
        ),
        const SizedBox(height: 24),
        StatGrid(
          children: [
            StatTile(label: 'صفحات اليوم', value: '$read'),
            StatTile(label: 'الهدف اليومي', value: '$g'),
            StatTile(label: 'نسبة الإتمام', value: percentText(pct)),
            StatTile(
              label: 'مدة القراءة',
              value: durationText(rec?.readingSeconds ?? 0),
            ),
          ],
        ),
      ],
    );
  }

  Widget _weekly(
    BuildContext context,
    List<ReadingDay> days,
    String today,
    int goal,
  ) {
    final r = weeklyReport(days, today, goal);
    final best = r.bestDay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          children: [
            StatTile(label: 'مجموع الصفحات', value: '${r.totalPages}'),
            StatTile(
              label: 'المعدل اليومي',
              value: r.averagePages.toStringAsFixed(1),
              caption: 'صفحة في اليوم',
            ),
            // "x من 7" rather than "x / 7": a slash between numbers is
            // reordered by the RTL bidi algorithm and reads backwards.
            StatTile(label: 'أيام إتمام الهدف', value: '${r.goalsMet} من 7'),
            StatTile(
              label: 'أفضل يوم',
              value: best == null ? '—' : pagesText(best.pages),
              caption: best == null ? null : dayTitle(best.day, today: today),
            ),
          ],
        ),
        const SizedBox(height: 24),
        _ChartCard(
          title: 'آخر سبعة أيام',
          child: PagesBarChart(
            days: r.days,
            axisLabel: (i) {
              final d = dayDate(r.days[i].day);
              return r.days[i].day == today
                  ? 'اليوم'
                  : kArabicWeekdays[d.weekday - 1];
            },
          ),
        ),
      ],
    );
  }

  Widget _monthly(
    BuildContext context,
    List<ReadingDay> days,
    String today,
    int goal,
  ) {
    final r = monthlyReport(days, _year, _month, today, goal);
    final t = dayDate(today);
    final isCurrent = _year == t.year && _month == t.month;
    final first = days.isEmpty ? null : dayDate(days.first.day);
    final canBack =
        first != null &&
        DateTime(_year, _month).isAfter(DateTime(first.year, first.month));

    void shift(int delta) => setState(() {
      final d = DateTime(_year, _month + delta);
      _year = d.year;
      _month = d.month;
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'الشهر السابق',
              onPressed: canBack ? () => shift(-1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
            Expanded(
              child: Text(
                monthTitle(_year, _month),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'الشهر التالي',
              onPressed: isCurrent ? null : () => shift(1),
              icon: const Icon(Icons.chevron_left),
            ),
          ],
        ),
        const SizedBox(height: 12),
        StatGrid(
          children: [
            StatTile(label: 'مجموع الصفحات', value: '${r.totalPages}'),
            StatTile(
              label: 'المعدل اليومي',
              value: r.averagePages.toStringAsFixed(1),
              caption: 'صفحة في اليوم',
            ),
            StatTile(label: 'أيام إتمام الهدف', value: '${r.goalsMet}'),
            StatTile(label: 'أيام القراءة', value: '${r.activeDays}'),
            StatTile(label: 'أطول سلسلة', value: daysText(r.longestStreak)),
          ],
        ),
        const SizedBox(height: 24),
        _ChartCard(
          title: 'الصفحات يومياً',
          child: PagesBarChart(
            days: r.days,
            axisLabel: (i) {
              final d = dayDate(r.days[i].day).day;
              return d == 1 || d % 5 == 0 ? '$d' : null;
            },
          ),
        ),
        const SizedBox(height: 16),
        _ChartCard(
          title: 'نشاط الشهر',
          child: ReadingCalendar(
            year: _year,
            month: _month,
            byDay: indexDays(days),
            today: today,
            onDayTap: (d) => showDayDetails(context, ref, d),
          ),
        ),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SectionTitle(title), child],
      ),
    ),
  );
}
