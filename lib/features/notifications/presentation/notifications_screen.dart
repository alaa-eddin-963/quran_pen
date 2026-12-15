import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/data/account_service.dart';
import '../data/local_notifications.dart';
import '../data/notification_prefs.dart';

/// Settings → Notifications. Permission is asked for only when the reader
/// turns a notification on.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(notificationPrefsProvider);
    final n = ref.read(notificationPrefsProvider.notifier);
    final friends = ref.watch(friendPushReadyProvider);
    final signedIn = friends && ref.watch(accountProvider).value != null;
    final text = Theme.of(context).textTheme;

    Future<void> set(NotificationPrefs next, {required bool turningOn}) async {
      if (turningOn) {
        var granted = false;
        try {
          granted = await ref
              .read(localNotificationsProvider)
              .requestPermission();
        } on Object catch (e) {
          debugPrint('Notification permission: $e');
        }
        if (!granted) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'الإشعارات متوقفة. فعّلها لهذا التطبيق من إعدادات الجهاز.',
                ),
              ),
            );
          }
          return;
        }
      }
      // Read again: another switch may have changed while asking.
      n.update(next);
    }

    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title,
        style: text.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );

    Widget time(String title, int minutes, ValueChanged<int> onPicked) {
      final value = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
      return ListTile(
        title: Text(title),
        trailing: Text(value.format(context), style: text.titleMedium),
        onTap: () async {
          final picked = await showTimePicker(
            context: context,
            initialTime: value,
          );
          if (picked != null) onPicked(picked.hour * 60 + picked.minute);
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('الإشعارات')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              section('وِردك'),
              SwitchListTile(
                title: const Text('تذكير يومي بالوِرد'),
                subtitle: const Text('لا يصلك إذا أتممت وِرد اليوم'),
                value: p.reminder,
                onChanged: (v) => set(p.copyWith(reminder: v), turningOn: v),
              ),
              if (p.reminder)
                time(
                  'وقت التذكير',
                  p.reminderMinutes,
                  (m) => n.update(p.copyWith(reminderMinutes: m)),
                ),
              SwitchListTile(
                title: const Text('تنبيه قبل انقطاع السلسلة'),
                subtitle: const Text('الساعة 8 مساءً إذا لم تقرأ شيئاً بعد'),
                value: p.streak,
                onChanged: (v) => set(p.copyWith(streak: v), turningOn: v),
              ),
              if (friends) ...[
                section('من الأصدقاء'),
                if (!signedIn)
                  const ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('سجّل الدخول لتصلك إشعارات أصدقائك'),
                  ),
                SwitchListTile(
                  title: const Text('عندما يُتمّ صديق وِرده'),
                  value: p.friendFinished,
                  onChanged: signedIn
                      ? (v) => set(p.copyWith(friendFinished: v), turningOn: v)
                      : null,
                ),
                SwitchListTile(
                  title: const Text('تذكير أو تهنئة من صديق'),
                  value: p.nudges,
                  onChanged: signedIn
                      ? (v) => set(p.copyWith(nudges: v), turningOn: v)
                      : null,
                ),
                SwitchListTile(
                  title: const Text('ساعات الهدوء'),
                  subtitle: const Text('لا تصلك إشعارات الأصدقاء خلالها'),
                  value: p.quiet,
                  onChanged: (v) => n.update(p.copyWith(quiet: v)),
                ),
                if (p.quiet) ...[
                  time(
                    'من',
                    p.quietFrom,
                    (m) => n.update(p.copyWith(quietFrom: m)),
                  ),
                  time(
                    'إلى',
                    p.quietTo,
                    (m) => n.update(p.copyWith(quietTo: m)),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
