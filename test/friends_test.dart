import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_pen/features/account/data/account_service.dart';
import 'package:quran_pen/features/account/presentation/account_screen.dart';
import 'package:quran_pen/features/friends/data/friends_providers.dart';
import 'package:quran_pen/features/friends/data/friends_store.dart';
import 'package:quran_pen/features/friends/domain/challenge.dart';
import 'package:quran_pen/features/friends/domain/friend_summary.dart';
import 'package:quran_pen/features/friends/presentation/friends_button.dart';
import 'package:quran_pen/features/friends/presentation/friends_format.dart';
import 'package:quran_pen/features/friends/presentation/friends_screen.dart';
import 'package:quran_pen/features/notifications/data/push_registrar.dart';
import 'package:quran_pen/features/reading_progress/data/reading_providers.dart';
import 'package:quran_pen/features/reading_progress/domain/reading_day.dart';
import 'package:quran_pen/features/settings/data/app_settings.dart';
import 'package:quran_pen/features/sync/data/position_sync.dart';
import 'package:quran_pen/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

ReadingDay day(String d, int pages, [int goal = 10]) =>
    ReadingDay(day: d, pagesRead: pages, goalPages: goal, readingSeconds: 60);

const kMe = FriendsProfile(name: 'أنا', code: 'ABCD2345', sharing: true);

Friendship friend(String uid, String name) => Friendship(
  id: 'f_$uid',
  friendUid: uid,
  friendName: name,
  status: FriendshipStatus.accepted,
  incoming: false,
);

FriendSummary read(String name, int pages, {int goal = 10}) => FriendSummary(
  name: name,
  day: '2026-12-06',
  todayPages: pages,
  goalPages: goal,
  streak: 1,
  longestStreak: 1,
);

/// Lets a few frames and microtasks run (streams, futures) without waiting
/// for animations that never settle (progress indicators).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('summary', () {
    const today = '2026-12-06';

    test('today, goal and streaks come from local days', () {
      final s = buildSummary(
        name: '  سارة  ',
        days: [
          day('2026-12-03', 4),
          day('2026-12-04', 12),
          day('2026-12-05', 3),
          day(today, 11),
        ],
        today: today,
        goalPages: 10,
      );
      expect(s.name, 'سارة');
      expect(s.day, today);
      expect(s.todayPages, 11);
      expect(s.goalMet, isTrue);
      expect(s.streak, 4);
      expect(s.longestStreak, 4);
    });

    test('nothing but the summary is shared', () {
      final s = buildSummary(
        name: 'A',
        days: const [],
        today: today,
        goalPages: 20,
      );
      expect(s.toMap().keys.toSet(), {
        'name',
        'day',
        'todayPages',
        'goalPages',
        'streak',
        'longestStreak',
      });
      expect(s.todayPages, 0);
      expect(s.streak, 0);
    });

    test('long names are clipped; clip never splits an emoji', () {
      final s = buildSummary(
        name: 'x' * 100,
        days: const [],
        today: today,
        goalPages: 10,
      );
      expect(s.name.length, kMaxNameLength);
      expect(clip('ab😀', 3), 'ab');
      expect(clip('abc', 5), 'abc');
    });

    test('round trips through a map', () {
      final s = buildSummary(
        name: 'عمر',
        days: [day(today, 3)],
        today: today,
        goalPages: 5,
      );
      final back = FriendSummary.fromMap(s.toMap())!;
      expect(back.sameAs(s), isTrue);
      expect(FriendSummary.fromMap({'day': 'bad'}), isNull);
      expect(FriendSummary.fromMap(null), isNull);
    });

    test('an old summary says nothing about today', () {
      final s = FriendSummary.fromMap({
        'name': 'A',
        'day': '2026-12-05',
        'todayPages': 7,
        'goalPages': 10,
        'streak': 3,
        'longestStreak': 9,
      })!;
      // Written yesterday: today's pages unknown, streak still alive.
      expect(s.pagesOn(today), 0);
      expect(s.streakOn(today), 3);
      // Two days later the streak is broken.
      expect(s.streakOn('2026-12-07'), 0);
      // Friend already on "tomorrow" (later timezone).
      expect(s.pagesOn('2026-12-04'), 7);
    });
  });

  group('invite codes', () {
    test('generated codes use only the safe alphabet', () {
      final r = math.Random(1);
      for (var i = 0; i < 200; i++) {
        final c = generateInviteCode(r);
        expect(c, hasLength(kCodeLength));
        expect(normalizeInviteCode(c), c);
        expect(RegExp(r'^[A-HJKMNP-Z2-9]{8}$').hasMatch(c), isTrue);
      }
    });

    test('typing is forgiving, wrong codes are rejected', () {
      expect(normalizeInviteCode('abcd-2345'), 'ABCD2345');
      expect(normalizeInviteCode(' AB CD 23 45 '), 'ABCD2345');
      expect(normalizeInviteCode('ABCD234'), isNull);
      expect(normalizeInviteCode('ABCD2340'), isNull); // 0 is not used
      expect(normalizeInviteCode('ABCDI345'), isNull); // nor I
      expect(normalizeInviteCode('ABCDL345'), isNull); // nor L
      expect(normalizeInviteCode('ABCDO345'), isNull); // nor O
      expect(normalizeInviteCode('ABCD1345'), isNull); // nor 1
      expect(formatInviteCode('ABCD2345'), 'ABCD-2345');
    });

    test('pair id is the same from both sides', () {
      expect(pairId('b', 'a'), 'a_b');
      expect(pairId('a', 'b'), 'a_b');
    });
  });

  group('nudge rules', () {
    const today = '2026-12-06';
    FriendSummary summary(int pages, {String day = today}) => FriendSummary(
      name: 'A',
      day: day,
      todayPages: pages,
      goalPages: 10,
      streak: 1,
      longestStreak: 1,
    );

    test('cheer a friend who met the goal, nudge the others', () {
      expect(nudgeKindFor(summary(10), today), NudgeKind.cheer);
      expect(nudgeKindFor(summary(3), today), NudgeKind.nudge);
      expect(nudgeKindFor(null, today), NudgeKind.nudge);
      // Met yesterday's goal: today is still to do.
      expect(
        nudgeKindFor(summary(20, day: '2026-12-05'), today),
        NudgeKind.nudge,
      );
    });

    test('one nudge per friend every 6 hours', () {
      final now = DateTime(2026, 12, 6, 12);
      expect(nextNudgeAt(null, now), isNull);
      expect(
        nextNudgeAt(now.subtract(const Duration(hours: 2)), now),
        DateTime(2026, 12, 6, 16),
      );
      expect(nextNudgeAt(now.subtract(const Duration(hours: 6)), now), isNull);
    });

    test('nudge documents', () {
      final at = DateTime(2026, 12, 6);
      final n = Nudge.fromMap('a_b', {
        'from': 'a',
        'to': 'b',
        'fromName': 'عمر',
        'kind': 'cheer',
        'sentAt': at,
        'seen': false,
      }, time: (v) => v as DateTime?)!;
      expect(n.fromUid, 'a');
      expect(n.kind, NudgeKind.cheer);
      expect(n.sentAt, at);
      expect(n.seen, isFalse);
      expect(n.key, isNot(Nudge.fromMap('a_b', {'from': 'a'})!.key));
      expect(Nudge.fromMap('x', const {}), isNull);
      expect(nudgeId('a', 'b'), 'a_b');
    });

    test('Arabic texts', () {
      final now = DateTime(2026, 12, 6, 12);
      expect(agoText(now, now), 'منذ لحظات');
      expect(
        agoText(now.subtract(const Duration(minutes: 2)), now),
        'منذ دقيقتين',
      );
      expect(
        agoText(now.subtract(const Duration(minutes: 5)), now),
        'منذ 5 دقائق',
      );
      expect(agoText(now.subtract(const Duration(hours: 1)), now), 'منذ ساعة');
      expect(
        agoText(now.subtract(const Duration(hours: 11)), now),
        'منذ 11 ساعة',
      );
      expect(messagesFromFriendsText(2), 'لديك رسالتان من أصدقائك.');
      expect(messagesFromFriendsText(3), 'لديك 3 رسائل من أصدقائك.');
    });
  });

  group('challenge', () {
    test('phases, day numbers and visibility', () {
      final c = challenge(start: '2026-12-04', days: 7);
      expect(c.endDay, '2026-12-10');
      expect(c.dayKeys, hasLength(7));
      expect(c.phaseOn('2026-12-03'), ChallengePhase.upcoming);
      expect(c.phaseOn('2026-12-04'), ChallengePhase.active);
      expect(c.dayNumberOn('2026-12-06'), 3);
      expect(c.phaseOn('2026-12-10'), ChallengePhase.active);
      expect(c.phaseOn('2026-12-11'), ChallengePhase.finished);
      expect(c.visibleOn('2026-12-17'), isTrue);
      expect(c.visibleOn('2026-12-18'), isFalse);
      // Across a month end.
      expect(challenge(start: '2026-12-30', days: 3).endDay, '2027-01-01');
    });

    test('day states and days met', () {
      final c = challenge(
        start: '2026-12-04',
        days: 7,
        progress: {
          'me': {'2026-12-04': 10, '2026-12-05': 4, '2026-12-06': 12},
        },
      );
      const today = '2026-12-07';
      expect(c.stateOf('me', '2026-12-04', today), ChallengeDayState.met);
      expect(c.stateOf('me', '2026-12-05', today), ChallengeDayState.partial);
      expect(c.stateOf('me', '2026-12-07', today), ChallengeDayState.today);
      expect(c.stateOf('me', '2026-12-08', today), ChallengeDayState.future);
      expect(c.stateOf('omar', '2026-12-04', today), ChallengeDayState.missed);
      expect(c.daysMet('me'), 2);
      expect(c.completedBy('me'), isFalse);
      expect(c.isInvited('lina'), isTrue);
      expect(c.isInvited('omar'), isFalse);
    });

    test('my progress covers challenge days up to today only', () {
      final c = challenge(start: '2026-12-04', days: 3);
      final mine = myChallengeProgress(c, [
        day('2026-12-03', 50), // before
        day('2026-12-04', 8),
        day('2026-12-05', 0),
        day('2026-12-06', 9), // after "today"
      ], '2026-12-05');
      expect(mine, {'2026-12-04': 8});
      expect(sameProgress({'2026-12-04': 8}, mine), isTrue);
      expect(sameProgress(null, mine), isFalse);
      expect(sameProgress(null, const {}), isTrue);
    });

    test('documents', () {
      final c = Challenge.fromMap('c1', {
        'creator': 'me',
        'goalPages': 10,
        'startDay': '2026-12-04',
        'days': 7,
        'members': ['me', 'omar'],
        'joined': ['me'],
        'names': {'me': 'أنا', 'omar': 'عمر'},
        'progress': {
          'me': {'2026-12-04': 11},
        },
      })!;
      expect(c.pagesOf('me', '2026-12-04'), 11);
      expect(c.nameOf('omar'), 'عمر');
      expect(Challenge.fromMap('c', {'creator': 'me'}), isNull);
      expect(
        Challenge.fromMap('c', {
          'creator': 'me',
          'goalPages': 10,
          'startDay': 'soon',
          'days': 7,
        }),
        isNull,
      );
    });

    test('limits match the rules', () {
      expect(kChallengeMaxMembers, 5); // the creator and four friends
      expect(kChallengeLengths, [3, 7, 14, 30]);
      expect(kChallengeMaxGoal, 604); // the whole Mushaf
    });
  });

  group('friendship', () {
    Map<String, dynamic> doc(String status, String requester) => {
      'members': ['me', 'you'],
      'requester': requester,
      'status': status,
      'names': {'me': 'Me', 'you': 'You'},
    };

    test('incoming, outgoing and accepted', () {
      final incoming = Friendship.fromMap('id', doc('pending', 'you'), 'me')!;
      expect(incoming.friendUid, 'you');
      expect(incoming.friendName, 'You');
      expect(incoming.incoming, isTrue);

      final outgoing = Friendship.fromMap('id', doc('pending', 'me'), 'me')!;
      expect(outgoing.incoming, isFalse);

      final friends = Friendship.fromMap('id', doc('accepted', 'me'), 'you')!;
      expect(friends.friendUid, 'me');
      expect(friends.status, FriendshipStatus.accepted);
      expect(friends.incoming, isFalse);
    });

    test('malformed documents are ignored', () {
      expect(
        Friendship.fromMap('id', {
          'members': ['x', 'y'],
        }, 'me'),
        isNull,
      );
      expect(
        Friendship.fromMap('id', {
          'members': ['me', 'me'],
        }, 'me'),
        isNull,
      );
      expect(Friendship.fromMap('id', const {}, 'me'), isNull);
    });
  });

  group('publisher', () {
    ProviderContainer container(
      FakeFriendsStore store,
      Stream<List<ReadingDay>> days,
    ) {
      final c = ProviderContainer(
        overrides: [
          accountServiceProvider.overrideWithValue(
            FakeAccounts(const Account(uid: 'me')),
          ),
          accountProvider.overrideWith(
            (_) => Stream.value(const Account(uid: 'me')),
          ),
          friendsStoreProvider.overrideWithValue(store),
          readingDaysProvider.overrideWith((_) => days),
          todayProvider.overrideWithValue('2026-12-06'),
          dailyGoalPagesProvider.overrideWithValue(10),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test(
      'publishes once per change and unpublishes when sharing stops',
      () async {
        final store = FakeFriendsStore()..profileValue = kMe;
        final days = StreamController<List<ReadingDay>>();
        final c = container(store, days.stream);
        // Listened to as the app does; an unlistened provider is paused.
        final publisher = c.listen(friendsPublisherProvider, (_, _) {}).read();

        days.add([day('2026-12-06', 4)]);
        await c.read(friendsProfileProvider.future);
        await pumpEventQueue();
        await publisher.publishNow();
        await publisher.publishNow(); // nothing changed: no second write
        expect(store.published, hasLength(1));
        expect(store.published.single.todayPages, 4);

        days.add([day('2026-12-06', 6)]);
        await pumpEventQueue();
        await publisher.flush();
        expect(store.published.last.todayPages, 6);
        expect(store.published, hasLength(2));

        // Saving the profile goes through the notifier only; the publisher
        // follows the profile by itself (no circular dependency).
        await c
            .read(friendsProfileProvider.notifier)
            .save(kMe.copyWith(sharing: false));
        await pumpEventQueue();
        expect(store.unpublished, 1);
        days.add([day('2026-12-06', 9)]);
        await pumpEventQueue();
        await publisher.publishNow();
        expect(store.published, hasLength(2));

        // Sharing back on publishes right away.
        await c.read(friendsProfileProvider.notifier).save(kMe);
        await pumpEventQueue();
        expect(store.published.last.todayPages, 9);
        await days.close();
      },
    );

    test('changes are debounced, and flushed when leaving the app', () {
      fakeAsync((async) {
        final store = FakeFriendsStore()..profileValue = kMe;
        final days = StreamController<List<ReadingDay>>();
        final c = container(store, days.stream);
        final publisher = c.listen(friendsPublisherProvider, (_, _) {}).read();
        c.read(friendsProfileProvider);
        async.flushMicrotasks();
        final first = store.published.length;

        // Pages turned one after another: one write, 20 s after the last.
        for (var pages = 1; pages <= 5; pages++) {
          days.add([day('2026-12-06', pages)]);
          async.elapse(const Duration(seconds: 5));
        }
        expect(store.published.length, first);
        async.elapse(FriendsPublisher.delay);
        expect(store.published.length, first + 1);
        expect(store.published.last.todayPages, 5);

        // A pending change is sent at once when the app is hidden.
        days.add([day('2026-12-06', 7)]);
        async.flushMicrotasks();
        publisher.flush();
        async.flushMicrotasks();
        expect(store.published.last.todayPages, 7);
        expect(store.published.length, first + 2);
        // ...and the timer does not send it a second time.
        async.elapse(FriendsPublisher.delay * 2);
        expect(store.published.length, first + 2);
        days.close();
      });
    });

    test('turning sharing off waits for a write in progress', () async {
      final gate = Completer<void>();
      final store = FakeFriendsStore()
        ..profileValue = kMe
        ..publishGate = gate.future;
      final c = container(store, Stream.value([day('2026-12-06', 3)]));
      final publisher = c.listen(friendsPublisherProvider, (_, _) {}).read();
      await c.read(friendsProfileProvider.future);
      await c.read(readingDaysProvider.future);
      await pumpEventQueue();

      // A write is under way (held at the gate)...
      final writing = publisher.publishNow();
      await pumpEventQueue();
      // ...when the reader turns sharing off.
      await c
          .read(friendsProfileProvider.notifier)
          .save(kMe.copyWith(sharing: false));
      await pumpEventQueue();
      expect(store.log, ['publish:start']); // the delete is waiting

      gate.complete();
      await writing;
      await pumpEventQueue();
      expect(store.log, ['publish:start', 'publish:end', 'unpublish']);
    });

    test('nothing is published before friends are set up', () async {
      final store = FakeFriendsStore();
      final c = container(store, Stream.value([day('2026-12-06', 3)]));
      final publisher = c.listen(friendsPublisherProvider, (_, _) {}).read();
      await c.read(friendsProfileProvider.future);
      await c.read(readingDaysProvider.future);
      await publisher.publishNow();
      expect(store.published, isEmpty);
    });
  });

  test('challenge progress is synced even with sharing off', () async {
    final store = FakeFriendsStore()
      ..profileValue = kMe.copyWith(sharing: false)
      ..challengeList.addAll([
        // Joined and active: written.
        challenge(id: 'active'),
        // Joined, already up to date: not written.
        challenge(
          id: 'same',
          progress: {
            'me': {'2026-12-05': 7, '2026-12-06': 4},
          },
        ),
        // Invited only: not written.
        challenge(id: 'invited', joined: const ['omar']),
        // Upcoming: not written.
        challenge(id: 'later', start: '2026-12-08'),
        // Ended long ago: not written.
        challenge(id: 'old', start: '2026-11-01'),
      ]);
    final c = ProviderContainer(
      overrides: [
        accountServiceProvider.overrideWithValue(
          FakeAccounts(const Account(uid: 'me')),
        ),
        accountProvider.overrideWith(
          (_) => Stream.value(const Account(uid: 'me')),
        ),
        friendsStoreProvider.overrideWithValue(store),
        readingDaysProvider.overrideWith(
          (_) => Stream.value([day('2026-12-05', 7), day('2026-12-06', 4)]),
        ),
        todayProvider.overrideWithValue('2026-12-06'),
        dailyGoalPagesProvider.overrideWithValue(10),
      ],
    );
    addTearDown(c.dispose);
    final publisher = c.listen(friendsPublisherProvider, (_, _) {}).read();
    await c.read(challengesProvider.future);
    await c.read(readingDaysProvider.future);
    await publisher.publishNow();
    expect(store.progressWrites.map((w) => w.$1), ['active']);
    expect(store.progressWrites.single.$2, {'2026-12-05': 7, '2026-12-06': 4});
    expect(store.published, isEmpty); // the summary stays private
  });

  group('screen', () {
    Future<FakeFriendsStore> pump(
      WidgetTester tester, {
      Account? account = const Account(uid: 'me'),
      FriendsProfile? profile,
      List<Friendship> friendships = const [],
      Map<String, FriendSummary> summaries = const {},
      List<Nudge> nudges = const [],
      List<Challenge> challenges = const [],
      bool tooSoon = false,
      String lang = 'ar',
      Size size = const Size(900, 1800),
      Widget home = const FriendsScreen(),
      FakeAccounts? accounts,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = FakeFriendsStore()
        ..profileValue = profile
        ..friendshipList = friendships
        ..summaries.addAll(summaries)
        ..nudgeList.addAll(nudges)
        ..challengeList.addAll(challenges)
        ..tooSoon = tooSoon;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountServiceProvider.overrideWithValue(
              accounts ?? FakeAccounts(account),
            ),
            accountProvider.overrideWith((_) => Stream.value(account)),
            friendsStoreProvider.overrideWithValue(store),
            readingDaysProvider.overrideWith((_) => Stream.value(const [])),
            todayProvider.overrideWithValue('2026-12-06'),
            dailyGoalPagesProvider.overrideWithValue(10),
          ],
          child: MaterialApp(
            locale: Locale(lang),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: home,
          ),
        ),
      );
      await settle(tester);
      return store;
    }

    testWidgets('signed out asks to sign in', (tester) async {
      await pump(tester, account: null);
      expect(find.text('تشجّعوا على الوِرد معاً'), findsOneWidget);
      expect(find.text('تسجيل الدخول'), findsOneWidget);
    });

    testWidgets('without Firebase there is no sign-in button', (tester) async {
      await pump(
        tester,
        account: null,
        accounts: FakeAccounts(null, available: false),
      );
      expect(find.textContaining('غير متاحة'), findsOneWidget);
      expect(find.text('تسجيل الدخول'), findsNothing);
    });

    testWidgets('first use picks a name', (tester) async {
      final store = await pump(tester);
      expect(find.text('الاسم الذي يراه أصدقاؤك'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'سارة');
      await tester.pump();
      await tester.tap(find.text('ابدأ'));
      await settle(tester);
      expect(store.profileValue?.name, 'سارة');
      expect(find.text('ABCD-2345'), findsOneWidget);
    });

    testWidgets('lists friends, requests and pending', (tester) async {
      final store = await pump(
        tester,
        profile: kMe,
        friendships: [
          friend('omar', 'عمر'),
          const Friendship(
            id: 'f2',
            friendUid: 'lina',
            friendName: 'لينا',
            status: FriendshipStatus.pending,
            incoming: true,
          ),
          const Friendship(
            id: 'f3',
            friendUid: 'sam',
            friendName: 'سامي',
            status: FriendshipStatus.pending,
            incoming: false,
          ),
        ],
        summaries: {
          'omar': const FriendSummary(
            name: 'عمر',
            day: '2026-12-06',
            todayPages: 12,
            goalPages: 10,
            streak: 5,
            longestStreak: 8,
          ),
        },
      );
      expect(find.text('ABCD-2345'), findsOneWidget);
      expect(find.text('عمر'), findsOneWidget);
      expect(find.text('أتمّ وِرد اليوم (12 من 10)'), findsOneWidget);
      expect(find.text('متتالية: 5 أيام · الأطول: 8 أيام'), findsOneWidget);
      expect(find.text('لينا'), findsOneWidget);
      expect(find.text('سامي'), findsOneWidget);

      await tester.tap(find.text('قبول'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.accepted, ['f2']);
    });

    testWidgets('a friend who shares nothing says so', (tester) async {
      await pump(tester, profile: kMe, friendships: [friend('omar', 'عمر')]);
      expect(find.text('لا يشارك وِرده الآن.'), findsOneWidget);
    });

    testWidgets('adding a friend sends the code', (tester) async {
      final store = await pump(tester, profile: kMe);
      await tester.tap(find.widgetWithText(FilledButton, 'إضافة صديق'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'wxyz-6789');
      await tester.pump();
      await tester.tap(find.text('إرسال الطلب'));
      await tester.pumpAndSettle();
      expect(store.added, ['WXYZ6789']);
      expect(find.textContaining('أُرسل الطلب'), findsOneWidget);
    });

    testWidgets('a wrong code is explained', (tester) async {
      final store = await pump(tester, profile: kMe);
      store.addError = FriendsError.codeNotFound;
      await tester.tap(find.widgetWithText(FilledButton, 'إضافة صديق'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'wxyz-6789');
      await tester.pump();
      await tester.tap(find.text('إرسال الطلب'));
      await tester.pumpAndSettle();
      expect(find.textContaining('لا يوجد قارئ بهذا الرمز'), findsOneWidget);
    });

    testWidgets('removing a friend asks first', (tester) async {
      final store = await pump(
        tester,
        profile: kMe,
        friendships: [friend('omar', 'عمر')],
      );
      await tester.tap(find.byTooltip('خيارات'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إزالة الصديق'));
      await tester.pumpAndSettle();
      expect(find.text('إزالة عمر؟'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'إزالة'));
      await tester.pumpAndSettle();
      expect(store.removed, ['f_omar']);
    });

    testWidgets('privacy: rename, stop sharing, new code', (tester) async {
      final store = await pump(tester, profile: kMe);
      await tester.tap(find.byTooltip('الخصوصية'));
      await tester.pumpAndSettle();
      expect(find.text('مشاركة وِردي'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'أبو عمر');
      await tester.tap(find.text('مشاركة وِردي'));
      await tester.pump();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(store.profileValue?.name, 'أبو عمر');
      expect(store.profileValue?.sharing, isFalse);
      expect(find.text('المشاركة متوقفة'), findsOneWidget);

      await tester.tap(find.byTooltip('الخصوصية'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('رمز دعوة جديد'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'رمز جديد'));
      await tester.pumpAndSettle();
      expect(find.text('WXYZ-6789'), findsOneWidget);
    });

    testWidgets('cheer or nudge depending on today', (tester) async {
      final store = await pump(
        tester,
        profile: kMe,
        friendships: [friend('omar', 'عمر'), friend('lina', 'لينا')],
        summaries: {'omar': read('عمر', 12), 'lina': read('لينا', 2)},
      );
      await tester.tap(find.widgetWithText(TextButton, 'تهنئة'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('أرسلت تهنئتك إلى عمر.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'تذكير'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.sent, [
        ('omar', NudgeKind.cheer),
        ('lina', NudgeKind.nudge),
      ]);
    });

    testWidgets('too soon says so', (tester) async {
      await pump(
        tester,
        profile: kMe,
        tooSoon: true,
        friendships: [friend('lina', 'لينا')],
        summaries: {'lina': read('لينا', 2)},
      );
      await tester.tap(find.widgetWithText(TextButton, 'تذكير'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('مرة كل 6 ساعات'), findsOneWidget);
    });

    testWidgets('received nudges are listed and dismissed', (tester) async {
      final store = await pump(
        tester,
        profile: kMe,
        nudges: [
          Nudge(
            id: 'omar_me',
            fromUid: 'omar',
            fromName: 'عمر',
            kind: NudgeKind.nudge,
            sentAt: DateTime.now().subtract(const Duration(minutes: 5)),
            seen: false,
          ),
          const Nudge(
            id: 'lina_me',
            fromUid: 'lina',
            fromName: 'لينا',
            kind: NudgeKind.cheer,
            sentAt: null,
            seen: true,
          ),
        ],
      );
      expect(find.text('من أصدقائك'), findsOneWidget);
      expect(find.text('عمر يذكّرك بوِرد اليوم.'), findsOneWidget);
      expect(find.text('منذ 5 دقائق'), findsOneWidget);
      expect(find.textContaining('لينا'), findsNothing); // already seen
      await tester.tap(find.byTooltip('إخفاء'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.seen, ['omar_me']);
    });

    testWidgets('the Friends button shows what is waiting', (tester) async {
      await pump(
        tester,
        profile: kMe,
        home: const Scaffold(body: Center(child: FriendsButton())),
        nudges: [
          for (final (i, seen) in [(1, false), (2, false), (3, true)])
            Nudge(
              id: 'u${i}_me',
              fromUid: 'u$i',
              fromName: 'U$i',
              kind: NudgeKind.nudge,
              sentAt: DateTime.now(),
              seen: seen,
            ),
        ],
      );
      expect(find.text('2'), findsOneWidget);
      expect(find.byTooltip('أصدقاء الوِرد (2)'), findsOneWidget);
      await tester.tap(find.byType(FriendsButton));
      await tester.pumpAndSettle();
      expect(find.text('أصدقاء الوِرد'), findsOneWidget); // the screen title
    });

    testWidgets('no badge when nothing is waiting', (tester) async {
      await pump(
        tester,
        account: null,
        home: const Scaffold(body: Center(child: FriendsButton())),
      );
      expect(find.byTooltip('أصدقاء الوِرد'), findsOneWidget);
      final badge = tester.widget<Badge>(find.byType(Badge));
      expect(badge.isLabelVisible, isFalse);
    });

    testWidgets('a challenge invitation can be joined', (tester) async {
      final store = await pump(
        tester,
        profile: kMe,
        friendships: [friend('omar', 'عمر')],
        challenges: [
          challenge(joined: const ['omar']),
        ],
      );
      expect(find.text('عمر يدعوك إلى تحدٍّ'), findsOneWidget);
      expect(find.text('10 صفحات يومياً · 7 أيام'), findsOneWidget);
      await tester.tap(find.text('انضمام'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.joinedIds, ['c1']);
    });

    testWidgets('a challenge invitation can be declined', (tester) async {
      final store = await pump(
        tester,
        profile: kMe,
        friendships: [friend('omar', 'عمر')],
        challenges: [
          challenge(joined: const ['omar']),
        ],
      );
      await tester.tap(find.widgetWithText(TextButton, 'رفض'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.leftIds, ['c1']);
    });

    testWidgets('a running challenge shows everyone', (tester) async {
      await pump(
        tester,
        profile: kMe,
        friendships: [friend('omar', 'عمر')],
        challenges: [
          challenge(
            progress: {
              'me': {'2026-12-04': 10, '2026-12-05': 12},
              'omar': {'2026-12-04': 10},
            },
          ),
        ],
      );
      expect(find.text('10 صفحات يومياً · 7 أيام'), findsOneWidget);
      expect(find.textContaining('اليوم 3 من 7'), findsOneWidget);
      expect(find.textContaining('ينتهي 10 ديسمبر'), findsOneWidget);
      expect(find.text('أنت'), findsOneWidget);
      expect(find.text('أتمّ 2 من 7'), findsOneWidget);
      expect(find.text('أتمّ 1 من 7'), findsOneWidget);
      expect(find.text('بانتظار: لينا'), findsOneWidget);
      // One dot per day per player.
      expect(find.byType(Tooltip), findsAtLeastNWidgets(14));
    });

    testWidgets('a member leaves; the creator deletes for everyone', (
      tester,
    ) async {
      final store = await pump(
        tester,
        profile: kMe,
        friendships: [friend('omar', 'عمر')],
        challenges: [
          challenge(id: 'theirs'),
          challenge(
            id: 'mine',
            creator: 'me',
            members: const ['me', 'omar'],
            joined: const ['me', 'omar'],
            start: '2026-12-05',
          ),
        ],
      );
      final menus = find.byTooltip('خيارات التحدي');
      expect(menus, findsNWidgets(2));

      await tester.tap(menus.first); // 'theirs' started first
      await tester.pumpAndSettle();
      await tester.tap(find.text('مغادرة التحدي'));
      await tester.pumpAndSettle();
      expect(find.text('مغادرة التحدي؟'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'مغادرة'));
      await tester.pumpAndSettle();

      await tester.tap(menus.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف التحدي'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ينهيه للجميع'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
      await tester.pumpAndSettle();
      expect(store.leftIds, ['theirs', 'mine']);
    });

    testWidgets('starting a challenge with a friend', (tester) async {
      final store = await pump(
        tester,
        profile: kMe,
        friendships: [friend('omar', 'عمر'), friend('lina', 'لينا')],
      );
      await tester.tap(find.text('تحدٍّ جديد'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '15');
      await tester.tap(find.text('14 يوماً'));
      await tester.tap(find.text('غداً'));
      await tester.tap(find.widgetWithText(CheckboxListTile, 'لينا'));
      await tester.pump();
      await tester.ensureVisible(find.text('ابدأ التحدي'));
      await tester.tap(find.text('ابدأ التحدي'));
      await tester.pumpAndSettle();
      expect(store.created, [
        {
          'goal': 15,
          'start': '2026-12-07',
          'days': 14,
          'friends': ['lina'],
        },
      ]);
    });

    testWidgets('at most four friends per challenge, goal within the Mushaf', (
      tester,
    ) async {
      await pump(
        tester,
        profile: kMe,
        size: const Size(900, 2400),
        friendships: [for (var i = 1; i <= 6; i++) friend('u$i', 'صديق $i')],
      );
      await tester.tap(find.text('تحدٍّ جديد'));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 4; i++) {
        await tester.tap(find.widgetWithText(CheckboxListTile, 'صديق $i'));
        await tester.pump();
      }
      final fifth = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'صديق 5'),
      );
      expect(fifth.onChanged, isNull);
      await tester.enterText(find.byType(TextField), '605');
      await tester.pump();
      expect(find.text('من 1 إلى 604'), findsOneWidget);
      final start = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'ابدأ التحدي'),
      );
      expect(start.onPressed, isNull);
    });

    testWidgets('the badge counts invitations too', (tester) async {
      await pump(
        tester,
        profile: kMe,
        home: const Scaffold(body: Center(child: FriendsButton())),
        challenges: [
          challenge(id: 'a', joined: const ['omar']), // invited
          challenge(id: 'b'), // joined already
          challenge(id: 'c', joined: const ['omar'], start: '2026-11-01'),
        ],
        nudges: [
          Nudge(
            id: 'omar_me',
            fromUid: 'omar',
            fromName: 'عمر',
            kind: NudgeKind.nudge,
            sentAt: DateTime.now(),
            seen: false,
          ),
        ],
      );
      // One unseen nudge + one open invitation (the finished one is not).
      expect(find.byTooltip('أصدقاء الوِرد (2)'), findsOneWidget);
    });

    for (final lang in ['ar', 'en']) {
      testWidgets('challenges fit on a narrow phone ($lang)', (tester) async {
        const long = 'عبد الرحمن بن محمد الطويل الاسم جداً جداً';
        await pump(
          tester,
          lang: lang,
          size: const Size(340, 2000),
          profile: kMe,
          friendships: [friend('omar', long)],
          challenges: [
            for (final (id, days, start, joined) in [
              ('a', 30, '2026-11-20', const ['omar', 'me']),
              ('b', 7, '2026-12-04', const ['omar']),
              ('c', 30, '2026-11-01', const ['omar', 'me']),
              ('d', 14, '2026-12-07', const ['omar', 'me']),
            ])
              Challenge(
                id: id,
                creator: 'omar',
                goalPages: 604,
                startDay: start,
                days: days,
                members: const ['omar', 'me', 'u3', 'u4', 'u5'],
                joined: joined,
                names: const {
                  'omar': long,
                  'me': 'أنا',
                  'u3': long,
                  'u4': long,
                  'u5': long,
                },
                progress: const {
                  'me': {'2026-12-01': 3, '2026-12-05': 604},
                },
              ),
          ],
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('new challenge sheet fits on a narrow phone ($lang)', (
        tester,
      ) async {
        const long = 'عبد الرحمن بن محمد الطويل الاسم جداً جداً';
        await pump(
          tester,
          lang: lang,
          size: const Size(340, 700),
          profile: kMe,
          friendships: [for (var i = 1; i <= 5; i++) friend('u$i', '$long $i')],
        );
        await tester.tap(find.text('تحدٍّ جديد'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    for (final lang in ['ar', 'en']) {
      testWidgets('long names fit on a narrow phone ($lang)', (tester) async {
        const long = 'عبد الرحمن بن محمد الطويل الاسم جداً Abdulrahman';
        await pump(
          tester,
          lang: lang,
          size: const Size(340, 1400),
          profile: kMe.copyWith(sharing: false),
          nudges: [
            for (final kind in NudgeKind.values)
              Nudge(
                id: '${kind.name}_me',
                fromUid: 'u1',
                fromName: long,
                kind: kind,
                sentAt: DateTime.now().subtract(const Duration(hours: 3)),
                seen: false,
              ),
          ],
          friendships: [
            for (final (i, status, incoming) in [
              (1, FriendshipStatus.accepted, false),
              (2, FriendshipStatus.pending, true),
              (3, FriendshipStatus.pending, false),
              (4, FriendshipStatus.accepted, false),
            ])
              Friendship(
                id: 'f$i',
                friendUid: 'u$i',
                friendName: '$long $i',
                status: status,
                incoming: incoming,
              ),
          ],
          summaries: {
            'u1': const FriendSummary(
              name: long,
              day: '2026-12-06',
              todayPages: 604,
              goalPages: 604,
              streak: 365,
              longestStreak: 1000,
            ),
          },
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('setup and sign-in fit on a narrow phone ($lang)', (
        tester,
      ) async {
        await pump(tester, lang: lang, size: const Size(340, 700));
        expect(tester.takeException(), isNull);
        await pump(
          tester,
          lang: lang,
          size: const Size(340, 700),
          account: null,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('the app announces a nudge and opens Friends', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    final store = FakeFriendsStore()
      ..profileValue = kMe
      ..nudgeList.add(
        Nudge(
          id: 'omar_me',
          fromUid: 'omar',
          fromName: 'عمر',
          kind: NudgeKind.cheer,
          sentAt: DateTime.now(),
          seen: false,
        ),
      );
    const account = Account(uid: 'me');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs!),
          accountServiceProvider.overrideWithValue(FakeAccounts(account)),
          accountProvider.overrideWith((_) => Stream.value(account)),
          friendsStoreProvider.overrideWithValue(store),
          readingDaysProvider.overrideWith((_) => Stream.value(const [])),
        ],
        child: const QuranPenApp(home: Scaffold()),
      ),
    );
    await settle(tester);
    expect(
      find.text('عمر يهنّئك على إتمام وِرد اليوم. بارك الله فيك!'),
      findsOneWidget,
    );
    await tester.tap(find.text('عرض'));
    await tester.pumpAndSettle();
    expect(find.text('من أصدقائك'), findsOneWidget);
  });

  group('account', () {
    testWidgets('deleting the account removes friends data first', (
      tester,
    ) async {
      const account = Account(uid: 'me', email: 'me@example.com');
      final accounts = FakeAccounts(account);
      final store = FakeFriendsStore()..log = accounts.log;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountServiceProvider.overrideWithValue(accounts),
            accountProvider.overrideWith((_) => Stream.value(account)),
            friendsStoreProvider.overrideWithValue(store),
            sharedPrefsProvider.overrideWithValue(await _emptyPrefs()),
            positionStoreProvider.overrideWithValue(_Positions(accounts.log)),
            pushStoreProvider.overrideWithValue(_Pushes(accounts.log)),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const AccountScreen(),
          ),
        ),
      );
      await settle(tester);
      expect(find.text('me@example.com'), findsOneWidget);
      await tester.tap(find.text('حذف الحساب'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
      await tester.pumpAndSettle();
      expect(accounts.log, [
        'deleteAll:me',
        'deletePosition:me',
        'deletePush:me',
        'deleteUser',
      ]);
    });

    testWidgets('if friends data cannot be deleted, the account stays', (
      tester,
    ) async {
      const account = Account(uid: 'me', email: 'me@example.com');
      final accounts = FakeAccounts(account);
      final store = FakeFriendsStore()
        ..log = accounts.log
        ..deleteAllError = FriendsError.network;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountServiceProvider.overrideWithValue(accounts),
            accountProvider.overrideWith((_) => Stream.value(account)),
            friendsStoreProvider.overrideWithValue(store),
            sharedPrefsProvider.overrideWithValue(await _emptyPrefs()),
            positionStoreProvider.overrideWithValue(_Positions(accounts.log)),
            pushStoreProvider.overrideWithValue(_Pushes(accounts.log)),
          ],
          child: const MaterialApp(home: AccountScreen()),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('حذف الحساب'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
      await tester.pumpAndSettle();
      expect(accounts.log, isEmpty);
      expect(find.textContaining('فلم يُحذف الحساب'), findsOneWidget);
    });
  });
}

Future<SharedPreferences> _emptyPrefs() {
  SharedPreferences.setMockInitialValues({});
  return SharedPreferences.getInstance();
}

class _Positions implements PositionStore {
  _Positions(this.log);
  final List<String> log;
  @override
  Stream<ReadingPosition?> watch(String uid) => const Stream.empty();
  @override
  Future<void> save(String uid, ReadingPosition p) async {}
  @override
  Future<void> delete(String uid) async => log.add('deletePosition:$uid');
}

class _Pushes implements PushStore {
  _Pushes(this.log);
  final List<String> log;
  @override
  Future<void> save(String uid, String token, Map<String, Object> data) async {}
  @override
  Future<void> delete(String uid, String token) async {}
  @override
  Future<void> deleteAll(String uid) async => log.add('deletePush:$uid');
}

class FakeAccounts implements AccountService {
  FakeAccounts(this.user, {this.available = true});
  final Account? user;
  final log = <String>[];
  @override
  final bool available;
  @override
  Account? get current => user;
  @override
  Stream<Account?> changes() => Stream.value(user);
  @override
  Future<void> deleteUser({
    required Future<String?> Function() askPassword,
  }) async => log.add('deleteUser');
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class FakeFriendsStore implements FriendsStore {
  FriendsProfile? profileValue;
  final summaries = <String, FriendSummary>{};
  final published = <FriendSummary>[];
  final accepted = <String>[];
  final added = <String>[];
  final removed = <String>[];
  List<Friendship> friendshipList = const [];
  FriendsError? addError;
  FriendsError? deleteAllError;

  /// Order of writes, for tests that care about it.
  List<String> log = [];

  /// When set, a publish waits for it (a slow network write).
  Future<void>? publishGate;

  @override
  Future<FriendsProfile?> profile(String uid) async => profileValue;

  @override
  Future<FriendsProfile> createProfile(String uid, String name) async =>
      profileValue = FriendsProfile(
        name: name,
        code: 'ABCD2345',
        sharing: true,
      );

  @override
  Future<void> updateProfile(String uid, FriendsProfile p) async =>
      profileValue = p;

  @override
  Future<FriendsProfile> newCode(String uid, FriendsProfile p) async =>
      profileValue = p.copyWith(code: 'WXYZ6789');

  @override
  Future<void> publish(String uid, FriendSummary s) async {
    log.add('publish:start');
    if (publishGate != null) await publishGate;
    published.add(s);
    log.add('publish:end');
  }

  @override
  Future<void> unpublish(String uid) async {
    log.add('unpublish');
    unpublished++;
  }

  var unpublished = 0;

  @override
  Stream<List<Friendship>> friendships(String uid) =>
      Stream.value(friendshipList);

  @override
  Future<FriendSummary?> summary(String friendUid) async =>
      summaries[friendUid];

  @override
  Future<AddFriendResult> addByCode(
    String uid,
    String myName,
    String code,
  ) async {
    if (addError != null) throw FriendsException(addError!);
    added.add(code);
    return AddFriendResult.requested;
  }

  @override
  Future<void> accept(String uid, String myName, Friendship f) async =>
      accepted.add(f.id);

  @override
  Future<void> remove(String uid, Friendship f) async => removed.add(f.id);

  final nudgeList = <Nudge>[];
  final sent = <(String, NudgeKind)>[];
  final seen = <String>[];
  bool tooSoon = false;

  @override
  Stream<List<Nudge>> nudges(String uid) => Stream.value(nudgeList);

  @override
  Future<void> sendNudge(
    String uid,
    String myName,
    String friendUid,
    NudgeKind kind,
  ) async {
    if (tooSoon) throw const FriendsException(FriendsError.tooSoon);
    sent.add((friendUid, kind));
  }

  @override
  Future<void> markNudgeSeen(Nudge n) async => seen.add(n.id);

  final challengeList = <Challenge>[];
  final created = <Map<String, Object>>[];
  final joinedIds = <String>[];
  final leftIds = <String>[];
  final progressWrites = <(String, Map<String, int>)>[];

  @override
  Stream<List<Challenge>> challenges(String uid) => Stream.value(challengeList);

  @override
  Future<void> createChallenge(
    String uid,
    String myName, {
    required int goalPages,
    required String startDay,
    required int days,
    required Map<String, String> friends,
  }) async => created.add({
    'goal': goalPages,
    'start': startDay,
    'days': days,
    'friends': friends.keys.toList(),
  });

  @override
  Future<void> joinChallenge(String uid, String myName, Challenge c) async =>
      joinedIds.add(c.id);

  @override
  Future<void> leaveChallenge(String uid, Challenge c) async =>
      leftIds.add(c.id);

  @override
  Future<void> updateChallengeProgress(
    String uid,
    Challenge c,
    Map<String, int> pages,
  ) async => progressWrites.add((c.id, pages));

  @override
  Future<void> deleteAll(String uid) async {
    if (deleteAllError != null) throw FriendsException(deleteAllError!);
    log.add('deleteAll:$uid');
  }
}

Challenge challenge({
  String id = 'c1',
  String start = '2026-12-04',
  int days = 7,
  String creator = 'omar',
  List<String> members = const ['omar', 'me', 'lina'],
  List<String> joined = const ['omar', 'me'],
  Map<String, Map<String, int>> progress = const {},
}) => Challenge(
  id: id,
  creator: creator,
  goalPages: 10,
  startDay: start,
  days: days,
  members: members,
  joined: joined,
  names: const {'omar': 'عمر', 'me': 'أنا', 'lina': 'لينا'},
  progress: progress,
);
