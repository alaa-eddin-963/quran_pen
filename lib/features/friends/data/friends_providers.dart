import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/data/account_service.dart';
import '../../notifications/data/push_sender.dart';
import '../../reading_progress/data/reading_providers.dart';
import '../../reading_progress/domain/reading_day.dart';
import '../domain/challenge.dart';
import '../domain/friend_summary.dart';
import 'friends_store.dart';

/// The signed-in reader's friends profile; null when not set up yet or
/// signed out.
final friendsProfileProvider =
    AsyncNotifierProvider<FriendsProfileNotifier, FriendsProfile?>(
      FriendsProfileNotifier.new,
    );

class FriendsProfileNotifier extends AsyncNotifier<FriendsProfile?> {
  FriendsStore get _store => ref.read(friendsStoreProvider);

  @override
  Future<FriendsProfile?> build() async {
    final account = await ref.watch(accountProvider.future);
    if (account == null) return null;
    return _store.profile(account.uid);
  }

  String get _uid {
    final a = ref.read(accountServiceProvider).current;
    if (a == null) throw StateError('Not signed in');
    return a.uid;
  }

  // Deliberately never calls the publisher: the publisher listens to this
  // provider and reacts to every change (publish, or unpublish when sharing
  // is turned off). Calling it from here would be a circular dependency.

  Future<void> create(String name) async {
    state = AsyncData(await _store.createProfile(_uid, name));
  }

  Future<void> save(FriendsProfile p) async {
    await _store.updateProfile(_uid, p);
    state = AsyncData(p);
  }

  Future<void> newCode() async {
    final p = state.value;
    if (p == null) return;
    state = AsyncData(await _store.newCode(_uid, p));
  }
}

/// The reader's friendships (accepted and pending), live.
final friendshipsProvider = StreamProvider<List<Friendship>>((ref) {
  final account = ref.watch(accountProvider).value;
  if (account == null) return Stream.value(const []);
  return ref.watch(friendsStoreProvider).friendships(account.uid);
});

/// Nudges friends sent to the reader, newest first, live.
final nudgesProvider = StreamProvider<List<Nudge>>((ref) {
  final account = ref.watch(accountProvider).value;
  if (account == null) return Stream.value(const []);
  return ref.watch(friendsStoreProvider).nudges(account.uid);
});

/// Nudges not dismissed yet (badge on the Friends button, list on the
/// Friends screen).
final unseenNudgesProvider = Provider<List<Nudge>>(
  (ref) => [
    for (final n in ref.watch(nudgesProvider).value ?? const <Nudge>[])
      if (!n.seen) n,
  ],
);

/// Challenges the reader is in or invited to, live.
final challengesProvider = StreamProvider<List<Challenge>>((ref) {
  final account = ref.watch(accountProvider).value;
  if (account == null) return Stream.value(const []);
  return ref.watch(friendsStoreProvider).challenges(account.uid);
});

/// Invitations waiting for an answer (counted in the Friends badge).
final challengeInvitesProvider = Provider<List<Challenge>>((ref) {
  final uid = ref.watch(accountProvider).value?.uid;
  final today = ref.watch(todayProvider);
  return [
    for (final c in ref.watch(challengesProvider).value ?? const <Challenge>[])
      if (uid != null &&
          c.isInvited(uid) &&
          c.phaseOn(today) != ChallengePhase.finished)
        c,
  ];
});

/// Everything waiting on the Friends screen (the button's badge): unseen
/// nudges and challenge invitations.
final friendsBadgeProvider = Provider<int>(
  (ref) =>
      ref.watch(unseenNudgesProvider).length +
      ref.watch(challengeInvitesProvider).length,
);

/// One friend's summary. Fetched once; pull to refresh invalidates it.
final friendSummaryProvider = FutureProvider.family<FriendSummary?, String>(
  (ref, uid) => ref.watch(friendsStoreProvider).summary(uid),
);

/// Keeps `summaries/{uid}` in step with local reading, if the reader set up
/// friends and shares, and the reader's pages in the challenges they joined
/// (joining is agreeing to share with that challenge's members, even with
/// sharing off). Writes are debounced and skipped when nothing
/// changed, so turning pages does not mean a write per page.
///
/// Must be *listened to* (main uses `ref.listenManual`): Riverpod pauses a
/// provider that is only read, and its `ref.listen` subscriptions with it.
final friendsPublisherProvider = Provider<FriendsPublisher>((ref) {
  final p = FriendsPublisher(ref);
  ref.listen(accountProvider, (_, _) => p.schedule());
  ref.listen(friendsProfileProvider, (prev, next) {
    final was = prev?.value, now = next.value;
    if (now == null) return;
    if (!now.sharing) {
      if (was?.sharing ?? false) p.unpublish();
    } else {
      p.publishNow();
    }
  });
  ref.listen(readingDaysProvider, (_, _) => p.schedule());
  ref.listen(dailyGoalPagesProvider, (_, _) => p.schedule());
  ref.listen(todayProvider, (_, _) => p.schedule());
  ref.listen(challengesProvider, (_, _) => p.schedule());
  ref.onDispose(p.dispose);
  return p;
});

class FriendsPublisher {
  FriendsPublisher(this._ref);
  final Ref _ref;

  static const delay = Duration(seconds: 20);

  Timer? _timer;
  String? _lastUid;
  FriendSummary? _last;
  Future<void>? _running;

  void schedule() {
    _timer?.cancel();
    _timer = Timer(delay, publishNow);
  }

  /// Leaving the app: write now rather than wait.
  Future<void> flush() async {
    if (_timer?.isActive ?? false) await publishNow();
  }

  Future<void> publishNow() async {
    _timer?.cancel();
    // One write at a time; a later call waits and then writes the newest.
    while (_running != null) {
      await _running;
    }
    final run = _publish();
    _running = run;
    try {
      await run;
    } finally {
      _running = null;
    }
  }

  Future<void> _publish() async {
    final account = _ref.read(accountServiceProvider).current;
    if (account == null) return;
    final days = _ref.read(readingDaysProvider).value;
    if (days == null) return; // not loaded yet; a later change reschedules
    await _syncChallenges(account.uid, days);
    await _publishSummary(account.uid, days);
  }

  /// Writes the reader's pages to each joined challenge whose stored copy
  /// differs. The stored copy comes from the live stream, so a write is
  /// followed by an equal copy and nothing more happens.
  Future<void> _syncChallenges(String uid, List<ReadingDay> days) async {
    final today = _ref.read(todayProvider);
    final challenges = _ref.read(challengesProvider).value ?? const [];
    for (final c in challenges) {
      if (!c.joined.contains(uid)) continue;
      if (c.phaseOn(today) == ChallengePhase.upcoming) continue;
      // The day after the end still counts: last night's reading.
      if (dayIndex(today) > dayIndex(c.endDay) + 1) continue;
      final mine = myChallengeProgress(c, days, today);
      if (sameProgress(c.progress[uid], mine)) continue;
      try {
        await _ref
            .read(friendsStoreProvider)
            .updateChallengeProgress(uid, c, mine);
      } on FriendsException catch (e) {
        debugPrint('Challenge progress not saved: $e');
      }
    }
  }

  Future<void> _publishSummary(String uid, List<ReadingDay> days) async {
    final profile = _ref.read(friendsProfileProvider).value;
    if (profile == null || !profile.sharing) return;
    final summary = buildSummary(
      name: profile.name,
      days: days,
      today: _ref.read(todayProvider),
      goalPages: _ref.read(dailyGoalPagesProvider),
    );
    if (!(_lastUid == uid && (_last?.sameAs(summary) ?? false))) {
      try {
        await _ref.read(friendsStoreProvider).publish(uid, summary);
        _lastUid = uid;
        _last = summary;
      } on FriendsException catch (e) {
        // Offline: the next change or leaving the app tries again.
        debugPrint('Friends summary not published: $e');
        return;
      }
    }
    // Not awaited: a slow push server must not hold up the next write.
    if (summary.goalMet) {
      unawaited(_ref.read(pushSenderProvider).finished(summary.day));
    }
  }

  /// Sharing turned off: deletes the summary, after any write already
  /// under way, so that write cannot land after the delete.
  Future<void> unpublish() async {
    _timer?.cancel();
    final account = _ref.read(accountServiceProvider).current;
    if (account == null) return;
    while (_running != null) {
      await _running;
    }
    _last = null;
    try {
      await _ref.read(friendsStoreProvider).unpublish(account.uid);
    } on FriendsException catch (e) {
      debugPrint('Friends summary not removed: $e');
    }
  }

  void dispose() => _timer?.cancel();
}
