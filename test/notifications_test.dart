import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_pen/features/account/data/account_service.dart';
import 'package:quran_pen/features/notifications/data/local_notifications.dart';
import 'package:quran_pen/features/notifications/data/notification_prefs.dart';
import 'package:quran_pen/features/notifications/data/push_registrar.dart';
import 'package:quran_pen/features/notifications/data/push_sender.dart';
import 'package:quran_pen/features/notifications/data/reminder_scheduler.dart';
import 'package:quran_pen/features/notifications/domain/reminder_plan.dart';
import 'package:quran_pen/features/notifications/presentation/notifications_screen.dart';
import 'package:quran_pen/features/reading_progress/data/reading_providers.dart';
import 'package:quran_pen/features/reading_progress/domain/reading_day.dart';
import 'package:quran_pen/features/settings/data/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

ReadingDay day(String d, int pages) =>
    ReadingDay(day: d, pagesRead: pages, goalPages: 5, readingSeconds: 60);

class FakeLocal implements LocalNotifications {
  var allow = true;
  var asked = 0;
  final scheduled = <List<PlannedReminder>>[];
  @override
  Future<bool> requestPermission() async {
    asked++;
    return allow;
  }

  @override
  Future<void> schedule(List<PlannedReminder> plan) async =>
      scheduled.add(plan);
}

class FakeMessaging implements PushMessaging {
  var current = 'token1';
  var deleted = 0;
  @override
  Future<String?> token() async => current;
  @override
  Future<void> deleteToken() async => deleted++;
  @override
  Stream<String> get tokenRefresh => const Stream.empty();
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class FakePushStore implements PushStore {
  final devices = <String, Map<String, Object>>{};
  var writes = 0;
  @override
  Future<void> save(String uid, String token, Map<String, Object> data) async {
    writes++;
    devices['$uid/$token'] = data;
  }

  @override
  Future<void> delete(String uid, String token) async =>
      devices.remove('$uid/$token');
  @override
  Future<void> deleteAll(String uid) async =>
      devices.removeWhere((k, _) => k.startsWith('$uid/'));
}

class SignedIn implements AccountService {
  static const account = Account(uid: 'me');
  @override
  Account? get current => account;
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

Future<SharedPreferences> prefsWith([Map<String, Object> v = const {}]) {
  SharedPreferences.setMockInitialValues(v);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('reminder plan', () {
    final morning = DateTime(2026, 12, 14, 9);
    List<PlannedReminder> plan(
      List<ReadingDay> days, {
      DateTime? now,
      int? at = 18 * 60 + 30,
      bool streak = false,
    }) => planReminders(
      now: now ?? morning,
      days: days,
      goalPages: 5,
      reminderMinutes: at,
      streakWarning: streak,
    );

    test('one a day at the chosen time, two weeks ahead', () {
      final p = plan(const []);
      expect(p, hasLength(kReminderDaysAhead));
      expect(p.first.at, DateTime(2026, 12, 14, 18, 30));
      expect(p.last.at, DateTime(2026, 12, 27, 18, 30));
      expect(p.map((r) => r.id).toSet(), hasLength(kReminderDaysAhead));
    });

    test('none today once the goal is met or the time has passed', () {
      final tomorrow = DateTime(2026, 12, 15, 18, 30);
      expect(plan([day('2026-12-14', 5)]).first.at, tomorrow);
      expect(plan([day('2026-12-14', 2)]).first.at.day, 14, reason: 'partly');
      expect(
        plan(const [], now: DateTime(2026, 12, 14, 19)).first.at,
        tomorrow,
      );
    });

    test('streak warning on the evening the streak would break', () {
      List<PlannedReminder> streak(List<ReadingDay> d, {DateTime? now}) =>
          plan(d, now: now, at: null, streak: true);
      // Alive from yesterday, not read yet: tonight.
      expect(
        streak([day('2026-12-13', 1)]).single.at,
        DateTime(2026, 12, 14, 20),
      );
      // Read today: tomorrow night.
      expect(
        streak([day('2026-12-14', 1)]).single.at,
        DateTime(2026, 12, 15, 20),
      );
      expect(streak([day('2026-12-10', 9)]), isEmpty, reason: 'no streak');
      expect(
        streak([day('2026-12-13', 1)], now: DateTime(2026, 12, 14, 21)),
        isEmpty,
      );
    });
  });

  group('scheduler', () {
    Future<(ProviderContainer, FakeLocal)> make(List<ReadingDay> days) async {
      final local = FakeLocal();
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(await prefsWith()),
          localNotificationsProvider.overrideWithValue(local),
          readingDaysProvider.overrideWith((_) => Stream.value(days)),
          reminderClockProvider.overrideWithValue(
            () => DateTime(2026, 12, 14, 9),
          ),
        ],
      );
      addTearDown(c.dispose);
      return (c, local);
    }

    test('does nothing until asked; turning off cancels', () async {
      final (c, local) = await make(const []);
      fakeAsync((time) {
        c.listen(reminderSchedulerProvider, (_, _) {});
        time.elapse(const Duration(seconds: 5));
        expect(local.scheduled, isEmpty);
        expect(time.pendingTimers.where((t) => t.duration.inSeconds == 2), isEmpty);

        final n = c.read(notificationPrefsProvider.notifier);
        n.update(const NotificationPrefs(reminder: true));
        time.elapse(const Duration(seconds: 5));
        expect(local.scheduled.single, hasLength(kReminderDaysAhead));

        n.update(const NotificationPrefs());
        time.elapse(const Duration(seconds: 5));
        expect(local.scheduled.last, isEmpty);
        expect(local.scheduled, hasLength(2));
      });
    });
  });

  group('push registration', () {
    Future<(ProviderContainer, FakePushStore, FakeMessaging)> make({
      bool ready = true,
    }) async {
      final store = FakePushStore();
      final messaging = FakeMessaging();
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(await prefsWith()),
          accountServiceProvider.overrideWithValue(SignedIn()),
          accountProvider.overrideWith((_) => Stream.value(SignedIn.account)),
          pushStoreProvider.overrideWithValue(store),
          pushMessagingProvider.overrideWithValue(messaging),
          friendPushReadyProvider.overrideWithValue(ready),
        ],
      );
      addTearDown(c.dispose);
      c.listen(pushRegistrarProvider, (_, _) {});
      return (c, store, messaging);
    }

    void choose(ProviderContainer c, NotificationPrefs p) =>
        c.read(notificationPrefsProvider.notifier).update(p);

    test('only when asked for, with the choices and quiet hours', () async {
      final (c, store, messaging) = await make();
      final r = c.read(pushRegistrarProvider);
      await r.sync();
      expect(store.devices, isEmpty);

      choose(c, const NotificationPrefs(friendFinished: true));
      await r.sync();
      final d = store.devices['me/token1']!;
      expect(d['finished'], isTrue);
      expect(d['nudges'], isFalse);
      expect((d['quietFrom'], d['quietTo']), (22 * 60, 7 * 60));

      // A new token replaces the old one.
      messaging.current = 'token2';
      await r.sync();
      expect(store.devices.keys, ['me/token2']);

      choose(c, const NotificationPrefs());
      await r.sync();
      expect(store.devices, isEmpty);
      expect(messaging.deleted, 1);
    });

    test('no device is registered until the server is ready', () async {
      final (c, store, _) = await make(ready: false);
      choose(c, const NotificationPrefs(friendFinished: true, nudges: true));
      await c.read(pushRegistrarProvider).sync();
      expect(store.devices, isEmpty);
    });

    test('signing out removes this device and does not re-add it', () async {
      final (c, store, _) = await make();
      final r = c.read(pushRegistrarProvider);
      choose(c, const NotificationPrefs(nudges: true));
      await r.sync();
      await r.signOut();
      await r.sync();
      expect(store.devices, isEmpty);
    });

    test('account deletion removes every device', () async {
      final (c, store, _) = await make();
      final r = c.read(pushRegistrarProvider);
      store.devices['me/other-phone'] = {};
      choose(c, const NotificationPrefs(nudges: true));
      await r.sync();
      await r.erase('me');
      await r.sync();
      expect(store.devices, isEmpty);
    });
  });

  group('telling the push server', () {
    final posts = <(String, String, String)>[];
    var accept = true;

    Future<PushSender> make({String url = 'https://push.example'}) async {
      posts.clear();
      accept = true;
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(await prefsWith()),
          accountServiceProvider.overrideWithValue(SignedIn()),
          pushServerUrlProvider.overrideWithValue(url),
          idTokenProvider.overrideWithValue(() async => 'id-token'),
          pushPostProvider.overrideWithValue((u, token, body) async {
            posts.add(('$u', token, body));
            return accept;
          }),
        ],
      );
      addTearDown(c.dispose);
      return c.read(pushSenderProvider);
    }

    test('finishing is told once a day, retrying after a failure', () async {
      final sender = await make();
      accept = false;
      await sender.finished('2026-12-14');
      accept = true;
      await sender.finished('2026-12-14');
      await sender.finished('2026-12-14');
      expect(posts, hasLength(2));
      expect(posts.first, (
        'https://push.example',
        'id-token',
        '{"type":"finished"}',
      ));
      await sender.finished('2026-12-15');
      expect(posts, hasLength(3));
    });

    test('a nudge names the friend', () async {
      final sender = await make();
      await sender.nudge('omar');
      expect(posts.single.$3, '{"type":"nudge","to":"omar"}');
    });

    test('nothing is sent while there is no server', () async {
      final sender = await make(url: '');
      await sender.finished('2026-12-14');
      await sender.nudge('omar');
      expect(posts, isEmpty);
    });
  });

  testWidgets('a switch stays off when permission is refused; friend switches '
      'need an account', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final local = FakeLocal()..allow = false;
    final prefs = await prefsWith();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          localNotificationsProvider.overrideWithValue(local),
          accountProvider.overrideWith((_) => Stream.value(null)),
          friendPushReadyProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final daily = find.widgetWithText(SwitchListTile, 'تذكير يومي بالوِرد');
    await tester.tap(daily);
    await tester.pumpAndSettle();
    expect(local.asked, 1);
    expect(tester.widget<SwitchListTile>(daily).value, isFalse);

    local.allow = true;
    await tester.tap(daily);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(daily).value, isTrue);
    expect(find.text('وقت التذكير'), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'عندما يُتمّ صديق وِرده'),
          )
          .onChanged,
      isNull,
    );
  });

  testWidgets('friend switches are hidden while the server is not ready', (
    tester,
  ) async {
    final prefs = await prefsWith();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          pushServerUrlProvider.overrideWithValue(''),
          accountProvider.overrideWith((_) => Stream.value(SignedIn.account)),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('تذكير يومي بالوِرد'), findsOneWidget);
    expect(find.text('من الأصدقاء'), findsNothing);
    expect(find.text('ساعات الهدوء'), findsNothing);
  });
}
