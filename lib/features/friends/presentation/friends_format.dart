import 'package:flutter/material.dart';

import '../../reading_progress/domain/reading_day.dart';
import '../../reading_progress/presentation/progress_format.dart';
import '../domain/friend_summary.dart';

/// Arabic texts shared by the friends screens and the in-app message.

/// Arabic counted noun: 1 / 2 / 3–10 / 11+.
String _counted(int n, String one, String two, String few, String many) {
  if (n == 1) return one;
  if (n == 2) return two;
  if (n >= 3 && n <= 10) return '$n $few';
  return '$n $many';
}

/// "منذ 5 دقائق" for a nudge's time.
String agoText(DateTime then, DateTime now) {
  final d = now.difference(then);
  if (d.inMinutes < 1) return 'منذ لحظات';
  if (d.inHours < 1) {
    return 'منذ ${_counted(d.inMinutes, 'دقيقة', 'دقيقتين', 'دقائق', 'دقيقة')}';
  }
  if (d.inDays < 1) {
    return 'منذ ${_counted(d.inHours, 'ساعة', 'ساعتين', 'ساعات', 'ساعة')}';
  }
  return 'منذ ${_counted(d.inDays, 'يوم', 'يومين', 'أيام', 'يوماً')}';
}

/// "لديك 3 رسائل من أصدقائك."
String messagesFromFriendsText(int n) =>
    'لديك ${_counted(n, 'رسالة', 'رسالتان', 'رسائل', 'رسالة')} من أصدقائك.';

IconData nudgeIcon(NudgeKind kind) => switch (kind) {
  NudgeKind.cheer => Icons.celebration_outlined,
  NudgeKind.nudge => Icons.notifications_active_outlined,
};

String nudgeButtonLabel(NudgeKind kind) => switch (kind) {
  NudgeKind.cheer => 'تهنئة',
  NudgeKind.nudge => 'تذكير',
};

/// What a received nudge says. Also used for the message shown when one
/// arrives while the app is open.
String nudgeMessage(Nudge n) {
  final name = n.fromName.isEmpty ? 'صديقك' : n.fromName;
  return switch (n.kind) {
    NudgeKind.cheer => '$name يهنّئك على إتمام وِرد اليوم. بارك الله فيك!',
    NudgeKind.nudge => '$name يذكّرك بوِرد اليوم.',
  };
}

/// Confirmation after sending.
String nudgeSentText(NudgeKind kind, String name) => switch (kind) {
  NudgeKind.cheer => 'أرسلت تهنئتك إلى $name.',
  NudgeKind.nudge => 'ذكّرت $name بوِرد اليوم.',
};

/// "7 ديسمبر" for a `yyyy-MM-dd` key.
String shortDate(String key) {
  final d = dayDate(key);
  return '${d.day} ${kArabicMonths[d.month - 1]}';
}
