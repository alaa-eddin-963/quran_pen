import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_metadata.dart';
import '../data/reading_providers.dart';
import '../domain/reading_day.dart';
import '../domain/reading_stats.dart';
import 'progress_format.dart';
import 'widgets/progress_widgets.dart';

/// Reading activity by date, one month at a time, newest first.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  late int _year, _month;

  @override
  void initState() {
    super.initState();
    final t = dayDate(ref.read(todayProvider));
    _year = t.year;
    _month = t.month;
  }

  void _shift(int delta) => setState(() {
    final d = DateTime(_year, _month + delta);
    _year = d.year;
    _month = d.month;
  });

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final goal = ref.watch(dailyGoalPagesProvider);
    final days = ref.watch(readingDaysProvider).value ?? const [];
    final t = dayDate(today);
    final isCurrentMonth = _year == t.year && _month == t.month;
    final first = days.isEmpty ? null : dayDate(days.first.day);
    final canGoBack =
        first != null &&
        DateTime(_year, _month).isAfter(DateTime(first.year, first.month));

    final report = monthlyReport(days, _year, _month, today, goal);
    final rows = report.days.reversed.toList();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('سجل القراءة')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'الشهر السابق',
                      onPressed: canGoBack ? () => _shift(-1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            monthTitle(_year, _month),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            '${pagesText(report.totalPages)} • '
                            '${daysText(report.activeDays)} قراءة',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'الشهر التالي',
                      onPressed: isCurrentMonth ? null : () => _shift(1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: rows.isEmpty
                    ? const _Empty()
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, indent: 72),
                        itemBuilder: (context, i) =>
                            _DayRow(day: rows[i], today: today),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayRow extends ConsumerWidget {
  const _DayRow({required this.day, required this.today});
  final ReportDay day;
  final String today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final colors = ProgressColors.of(context);
    final rec = day.record;
    final pct = rec?.completion ?? 0;
    return ListTile(
      enabled: rec != null,
      onTap: rec == null ? null : () => showDayDetails(context, ref, day.day),
      leading: SizedBox.square(
        dimension: 40,
        child: rec == null
            ? Icon(Icons.remove, color: scheme.outlineVariant)
            : ProgressRing(value: pct, size: 40, stroke: 4),
      ),
      title: Text(dayTitle(day.day, today: today)),
      subtitle: Text(
        rec == null
            ? 'لا قراءة'
            : '${pagesText(rec.pagesRead)} من ${rec.goalPages} • '
                  '${durationText(rec.readingSeconds)}',
      ),
      trailing: rec == null
          ? null
          : Text(
              percentText(pct),
              style: TextStyle(
                color: rec.goalMet ? colors.complete : scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      'لا يوجد سجل لهذا الشهر بعد.',
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

/// Details of one day: totals plus the pages read, in order.
Future<void> showDayDetails(BuildContext context, WidgetRef ref, String day) {
  final today = ref.read(todayProvider);
  final rec = indexDays(ref.read(readingDaysProvider).value ?? const [])[day];
  final reads = ref.read(readingRepositoryProvider).pageReadsOn(day);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * 0.6,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              dayTitle(day, today: today),
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            StatGrid(
              children: [
                StatTile(
                  label: 'الصفحات',
                  value: '${rec?.pagesRead ?? 0}',
                  caption: 'الهدف ${rec?.goalPages ?? '—'}',
                ),
                StatTile(
                  label: 'نسبة الإتمام',
                  value: percentText(rec?.completion ?? 0),
                ),
                StatTile(
                  label: 'مدة القراءة',
                  value: durationText(rec?.readingSeconds ?? 0),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const SectionTitle('الصفحات المقروءة'),
            Expanded(
              child: FutureBuilder(
                future: reads,
                builder: (context, snap) {
                  final list = snap.data;
                  if (list == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (list.isEmpty) {
                    return const Center(child: Text('لا صفحات مسجّلة'));
                  }
                  return ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final r = list[i];
                      final t = r.readAt.toLocal();
                      return ListTile(
                        dense: true,
                        leading: Text('${r.pageNumber}'),
                        title: Text(
                          'سورة ${surahForPage(r.pageNumber).nameAr}',
                        ),
                        trailing: Text(
                          '${t.hour.toString().padLeft(2, '0')}:'
                          '${t.minute.toString().padLeft(2, '0')}',
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
