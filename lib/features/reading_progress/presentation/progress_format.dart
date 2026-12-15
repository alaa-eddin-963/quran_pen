import 'package:flutter/material.dart';

import '../domain/reading_day.dart';

/// Chart / calendar colours for reading progress. Validated with the dataviz
/// palette checker against the app's light (#FBF8F1) and dark (#121614)
/// surfaces. Light-mode CVD separation is 7.8 (floor band), so status is
/// never colour-only: "complete" is a filled disc, "partial" a ring.
class ProgressColors {
  const ProgressColors._(this.complete, this.partial);
  final Color complete;
  final Color partial;

  static ProgressColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const ProgressColors._(Color(0xFF30A273), Color(0xFFB48A26))
      : const ProgressColors._(Color(0xFF14915F), Color(0xFF9E7418));
}

const kArabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// Index 0 = Monday (DateTime.weekday - 1).
const kArabicWeekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

const kArabicWeekdaysShort = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];

String monthTitle(int year, int month) => '${kArabicMonths[month - 1]} $year';

/// e.g. "الخميس 30 أكتوبر".
String dayTitle(String key, {String? today}) {
  if (today != null) {
    if (key == today) return 'اليوم';
    if (key == addDays(today, -1)) return 'أمس';
  }
  final d = dayDate(key);
  return '${kArabicWeekdays[d.weekday - 1]} ${d.day} ${kArabicMonths[d.month - 1]}';
}

/// Arabic counted noun: 1 صفحة، 2 صفحتان، 3–10 صفحات، 11+ صفحة.
String _counted(int n, String one, String two, String few, String many) {
  if (n == 1) return one;
  if (n == 2) return two;
  if (n >= 3 && n <= 10) return '$n $few';
  return '$n $many';
}

String pagesText(int n) =>
    n == 0 ? 'لا صفحات' : _counted(n, 'صفحة واحدة', 'صفحتان', 'صفحات', 'صفحة');

String daysText(int n) =>
    n == 0 ? '0 يوم' : _counted(n, 'يوم واحد', 'يومان', 'أيام', 'يوماً');

String durationText(int seconds) {
  if (seconds <= 0) return '—';
  final m = (seconds / 60).round();
  if (m < 1) return 'أقل من دقيقة';
  if (m < 60) return '$m د';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? '$h س' : '$h س $r د';
}

String percentText(double v) => '${(v * 100).round()}%';
