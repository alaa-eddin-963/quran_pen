import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_pen/core/database/app_database.dart';
import 'package:quran_pen/features/reading_progress/data/reading_repository.dart';
import 'package:quran_pen/features/reading_progress/domain/reading_day.dart';
import 'package:quran_pen/features/reading_progress/domain/reading_stats.dart';
import 'package:quran_pen/features/reading_progress/domain/reading_tracker.dart';

// ---------------------------------------------------------------------------
// Test doubles

class FakeClock implements TrackerClock {
  FakeClock(this._now);
  DateTime _now;
  final List<_FakeTimer> _timers = [];

  @override
  DateTime now() => _now;

  @override
  TrackerTimer schedule(Duration delay, void Function() callback) {
    final t = _FakeTimer(_now.add(delay), callback);
    _timers.add(t);
    return t;
  }

  /// Advances time, firing due timers in order.
  void advance(Duration d) {
    final end = _now.add(d);
    while (true) {
      final due =
          _timers.where((t) => !t.cancelled && !t.due.isAfter(end)).toList()
            ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      _now = t.due;
      t.cancelled = true;
      t.callback();
    }
    _now = end;
  }

  /// Simulates a wall-clock jump (e.g. timezone change) without elapsed time
  /// semantics; pending timers keep their absolute due time.
  void jumpTo(DateTime t) => _now = t;

  int get pendingTimers => _timers.where((t) => !t.cancelled).length;
}

class _FakeTimer implements TrackerTimer {
  _FakeTimer(this.due, this.callback);
  final DateTime due;
  final void Function() callback;
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
}

class MemoryStore implements ReadingStore {
  final Map<String, Set<int>> pages = {};
  final Map<String, int> seconds = {};
  final Map<String, int> goals = {};
  int writes = 0;

  @override
  Future<Set<int>> pagesReadOn(String day) async => {...?pages[day]};

  @override
  Future<bool> recordPage(String day, int page, DateTime at, int goal) async {
    writes++;
    goals[day] = goal;
    return (pages[day] ??= {}).add(page);
  }

  @override
  Future<void> addReadingSeconds(String day, int s, int goal) async {
    writes++;
    goals[day] ??= goal;
    seconds[day] = (seconds[day] ?? 0) + s;
  }
}

ReadingDay rd(String day, int pages, {int goal = 5, int secs = 0}) =>
    ReadingDay(
      day: day,
      pagesRead: pages,
      goalPages: goal,
      readingSeconds: secs,
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late FakeClock clock;
  late MemoryStore store;
  late ReadingTracker tracker;
  var goal = 5;
  var reached = <int>[];

  setUp(() {
    clock = FakeClock(DateTime(2026, 10, 30, 9));
    store = MemoryStore();
    goal = 5;
    reached = [];
    tracker = ReadingTracker(
      store: store,
      goalPages: () => goal,
      clock: clock,
      minDwell: const Duration(seconds: 20),
      onGoalReached: reached.add,
    );
  });

  Future<void> settle() => tracker.idle;

  group('page counting', () {
    test('a page counts only after the minimum visible time', () async {
      await tracker.open(10);
      clock.advance(const Duration(seconds: 19));
      await settle();
      expect(store.pages['2026-10-30'], isNull);
      clock.advance(const Duration(seconds: 1));
      await settle();
      expect(store.pages['2026-10-30'], {10});
    });

    test('rapid swipes through pages count nothing', () async {
      await tracker.open(10);
      for (var p = 11; p <= 30; p++) {
        clock.advance(const Duration(seconds: 2));
        tracker.setPage(p);
      }
      clock.advance(const Duration(seconds: 5));
      await settle();
      expect(store.pages['2026-10-30'], isNull);
    });

    test('revisiting a page on the same day does not count it twice', () async {
      await tracker.open(10);
      clock.advance(const Duration(seconds: 25));
      tracker.setPage(11);
      clock.advance(const Duration(seconds: 25));
      tracker.setPage(10);
      clock.advance(const Duration(seconds: 60));
      await settle();
      expect(store.pages['2026-10-30'], {10, 11});
      expect(
        clock.pendingTimers,
        0,
        reason: 'no timer for an already-read page',
      );
    });

    test('the same page on the next day counts again', () async {
      await tracker.open(10);
      clock.advance(const Duration(seconds: 25));
      tracker.close();
      clock.jumpTo(DateTime(2026, 10, 31, 9));
      await tracker.open(10);
      clock.advance(const Duration(seconds: 25));
      await settle();
      expect(store.pages['2026-10-30'], {10});
      expect(store.pages['2026-10-31'], {10});
    });

    test(
      'dwell accumulates across a pause, but background time never counts',
      () async {
        await tracker.open(10);
        clock.advance(const Duration(seconds: 12));
        tracker.pause();
        clock.advance(const Duration(hours: 2)); // app in background
        await settle();
        expect(store.pages['2026-10-30'], isNull);
        tracker.resume();
        clock.advance(const Duration(seconds: 7));
        await settle();
        expect(store.pages['2026-10-30'], isNull);
        clock.advance(const Duration(seconds: 1));
        await settle();
        expect(store.pages['2026-10-30'], {10});
        // Reading time is written when the active segment ends.
        tracker.close();
        await settle();
        expect(
          store.seconds['2026-10-30'],
          12 + 8,
          reason: 'only visible time',
        );
      },
    );

    test(
      'a covering screen (settings) stops counting even after resume',
      () async {
        await tracker.open(10);
        tracker.setCovered(true);
        tracker.pause();
        tracker.resume(); // app returns from background, settings still open
        clock.advance(const Duration(minutes: 5));
        await settle();
        expect(store.pages['2026-10-30'], isNull);
        tracker.setCovered(false);
        clock.advance(const Duration(seconds: 20));
        await settle();
        expect(store.pages['2026-10-30'], {10});
      },
    );

    test('closing the reader mid-page loses only the uncounted page', () async {
      await tracker.open(10);
      clock.advance(const Duration(seconds: 30));
      tracker.setPage(11);
      clock.advance(const Duration(seconds: 10));
      tracker.close(); // app closed / killed
      clock.advance(const Duration(minutes: 1));
      await settle();
      expect(store.pages['2026-10-30'], {10});
      expect(store.seconds['2026-10-30'], 40);
    });

    test('reading time per page visit is capped (tablet left open)', () async {
      await tracker.open(10);
      clock.advance(const Duration(hours: 3));
      tracker.close();
      await settle();
      expect(store.seconds['2026-10-30'], 5 * 60);
    });
  });

  group('goal', () {
    test(
      'partial, then complete: the goal callback fires exactly once',
      () async {
        goal = 3;
        await tracker.open(1);
        for (var p = 2; p <= 5; p++) {
          clock.advance(const Duration(seconds: 21));
          await settle();
          if (p == 3) expect(reached, isEmpty, reason: '2 of 3: partial');
          tracker.setPage(p);
        }
        clock.advance(const Duration(seconds: 21));
        await settle();
        expect(store.pages['2026-10-30']!.length, 5);
        expect(reached, [3]);
      },
    );

    test('the goal in force is stored with the day', () async {
      goal = 2;
      await tracker.open(1);
      clock.advance(const Duration(seconds: 21));
      await settle();
      expect(store.goals['2026-10-30'], 2);
    });

    test('Juz goals convert to pages', () {
      expect(goalToPages(1, juz: true), 20);
      expect(goalToPages(3, juz: true), 60);
      expect(goalToPages(7, juz: false), 7);
      expect(goalToPages(0, juz: false), 1);
    });
  });

  group('midnight and timezones', () {
    test('a page finished after midnight counts for the new day; time is '
        'split across midnight', () async {
      clock = FakeClock(DateTime(2026, 10, 30, 23, 59, 50));
      tracker = ReadingTracker(
        store: store,
        goalPages: () => goal,
        clock: clock,
      );
      await tracker.open(7);
      clock.advance(const Duration(seconds: 20));
      tracker.close();
      await settle();
      expect(store.pages['2026-10-30'], isNull);
      expect(store.pages['2026-10-31'], {7});
      expect(store.seconds['2026-10-30'], 10);
      expect(store.seconds['2026-10-31'], 10);
    });

    test('splitByDay', () {
      final parts = splitByDay(
        DateTime(2026, 3, 1, 23, 0),
        DateTime(2026, 3, 2, 1, 30),
      );
      expect(parts.map((p) => (p.day, p.seconds)), [
        ('2026-03-01', 3600),
        ('2026-03-02', 5400),
      ]);
    });

    test('day keys are calendar dates; arithmetic ignores DST', () {
      expect(dayKey(DateTime(2026, 1, 5, 23, 59)), '2026-01-05');
      expect(addDays('2026-03-28', 2), '2026-03-30');
      expect(addDays('2026-12-31', 1), '2027-01-01');
      expect(dayIndex('2026-10-31') - dayIndex('2026-10-30'), 1);
    });

    test('a timezone change that moves the clock back a day does not '
        'double-count pages already read on that date', () async {
      await tracker.open(10);
      clock.advance(const Duration(seconds: 25));
      await settle();
      // Clock jumps back 10 hours (flight west) but stays on the same date.
      clock.jumpTo(DateTime(2026, 10, 30, 0, 30));
      tracker.setPage(11);
      tracker.setPage(10);
      clock.advance(const Duration(seconds: 25));
      await settle();
      expect(store.pages['2026-10-30'], {10});
    });
  });

  group('streaks', () {
    test('current and longest streak', () {
      final days = [
        rd('2026-10-01', 2),
        rd('2026-10-02', 1),
        rd('2026-10-03', 4),
        rd('2026-10-04', 3),
        // gap on the 5th
        rd('2026-10-06', 1),
        rd('2026-10-07', 5),
      ];
      final s = computeStreaks(days, '2026-10-07');
      expect(s.current, 2);
      expect(s.longest, 4);
      expect(s.activeDays, 6);
      expect(s.totalPages, 16);
    });

    test('not having read *yet* today keeps yesterday\'s streak alive', () {
      final days = [rd('2026-10-05', 1), rd('2026-10-06', 1)];
      expect(computeStreaks(days, '2026-10-07').current, 2);
      expect(
        computeStreaks(days, '2026-10-08').current,
        0,
        reason: 'a day missed',
      );
    });

    test('a day row with 0 pages (time only) is not an active day', () {
      final days = [rd('2026-10-06', 1), rd('2026-10-07', 0, secs: 300)];
      final s = computeStreaks(days, '2026-10-07');
      expect(s.current, 1);
      expect(s.activeDays, 1);
    });

    test('a timezone change putting the newest record "after" today does not '
        'reset the streak', () {
      final days = [
        rd('2026-10-06', 1),
        rd('2026-10-07', 1),
        rd('2026-10-08', 1),
      ];
      // Device now thinks it is still the 7th.
      expect(computeStreaks(days, '2026-10-07').current, 3);
    });
  });

  group('reports', () {
    final days = [
      rd('2026-10-24', 5, goal: 5, secs: 600),
      rd('2026-10-26', 2, goal: 5, secs: 300),
      rd('2026-10-27', 6, goal: 5, secs: 900),
      rd('2026-10-28', 5, goal: 4),
      rd('2026-10-30', 1, goal: 5),
    ];

    test('weekly report', () {
      final r = weeklyReport(days, '2026-10-30', 5);
      expect(r.days.first.day, '2026-10-24');
      expect(r.days.length, 7);
      expect(r.totalPages, 19);
      expect(r.averagePages, closeTo(19 / 7, 1e-9));
      expect(r.goalsMet, 3); // 24th, 27th, 28th (goal 4 that day)
      expect(r.bestDay!.day, '2026-10-27');
      expect(r.activeDays, 5);
      expect(
        r.days.firstWhere((d) => d.day == '2026-10-25').status,
        DayStatus.none,
      );
      expect(
        r.days.firstWhere((d) => d.day == '2026-10-26').status,
        DayStatus.partial,
      );
    });

    test(
      'monthly report excludes future days and finds the in-month streak',
      () {
        final r = monthlyReport(days, 2026, 10, '2026-10-30', 5);
        expect(r.days.length, 30);
        expect(r.totalPages, 19);
        expect(r.longestStreak, 3); // 26–28
        expect(r.goalsMet, 3);
        expect(r.totalSeconds, 1800);
        expect(r.averagePages, closeTo(19 / 30, 1e-9));
      },
    );

    test('a past month covers every day; a future month is empty', () {
      expect(monthlyReport(days, 2026, 9, '2026-10-30', 5).days.length, 30);
      expect(monthlyReport(days, 2026, 11, '2026-10-30', 5).days, isEmpty);
    });

    test('days without a record use the current goal for display', () {
      final r = weeklyReport(days, '2026-10-30', 8);
      expect(r.days.firstWhere((d) => d.day == '2026-10-29').goalPages, 8);
      expect(r.days.firstWhere((d) => d.day == '2026-10-28').goalPages, 4);
    });
  });

  group('SQLite persistence', () {
    test('records are idempotent and survive a restart', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var repo = ReadingRepository(db);
      expect(
        await repo.recordPage('2026-10-30', 3, DateTime(2026, 10, 30), 5),
        isTrue,
      );
      expect(
        await repo.recordPage('2026-10-30', 3, DateTime(2026, 10, 30), 5),
        isFalse,
      );
      await repo.recordPage('2026-10-30', 4, DateTime(2026, 10, 30), 5);
      await repo.addReadingSeconds('2026-10-30', 120, 5);
      await repo.addReadingSeconds('2026-10-30', 30, 5);

      // "Restart": new repository and tracker on the same database.
      repo = ReadingRepository(db);
      final days = await repo.watchDays().first;
      expect(days.single.pagesRead, 2);
      expect(days.single.readingSeconds, 150);
      expect(await repo.pagesReadOn('2026-10-30'), {3, 4});

      final t2 = ReadingTracker(
        store: repo,
        goalPages: () => 5,
        clock: FakeClock(DateTime(2026, 10, 30, 12)),
      );
      await t2.open(3);
      expect(t2.isActive, isTrue);
    });

    test(
      'a restarted tracker does not re-count pages read before the restart',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final repo = ReadingRepository(db);
        final c = FakeClock(DateTime(2026, 10, 30, 10));
        var t = ReadingTracker(store: repo, goalPages: () => 5, clock: c);
        await t.open(50);
        c.advance(const Duration(seconds: 25));
        await t.idle;
        t.close();

        t = ReadingTracker(store: repo, goalPages: () => 5, clock: c);
        await t.open(50);
        c.advance(const Duration(seconds: 25));
        await t.idle;
        final days = await repo.watchDays().first;
        expect(days.single.pagesRead, 1);
      },
    );

    test('changing the goal updates only today\'s snapshot', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ReadingRepository(db);
      await repo.recordPage('2026-10-29', 1, DateTime(2026, 10, 29), 5);
      await repo.recordPage('2026-10-30', 1, DateTime(2026, 10, 30), 5);
      await repo.updateDayGoal('2026-10-30', 10);
      final days = await repo.watchDays().first;
      expect(days.map((d) => (d.day, d.goalPages)), [
        ('2026-10-29', 5),
        ('2026-10-30', 10),
      ]);
    });

    test(
      'upgrading a version-1 database keeps annotations and bookmarks',
      () async {
        final db = AppDatabase(
          NativeDatabase.memory(
            setup: (raw) {
              raw.execute(
                'CREATE TABLE annotations (id TEXT NOT NULL PRIMARY KEY, '
                'page_number INTEGER NOT NULL, type INTEGER NOT NULL, '
                'color INTEGER NOT NULL, stroke_width REAL NOT NULL, '
                'seq INTEGER NOT NULL, created_at INTEGER NOT NULL, '
                'updated_at INTEGER NOT NULL, points_data BLOB NOT NULL)',
              );
              raw.execute(
                'CREATE TABLE bookmarks (id INTEGER NOT NULL PRIMARY KEY '
                'AUTOINCREMENT, page_number INTEGER NOT NULL UNIQUE, '
                "title TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL)",
              );
              raw.execute(
                "INSERT INTO annotations VALUES ('a1', 77, 0, 0, 0.003, 1, 0, 0, "
                "x'0100000000000000')",
              );
              raw.execute(
                "INSERT INTO bookmarks (page_number, title, created_at) "
                "VALUES (77, 'x', 0)",
              );
              raw.execute('PRAGMA user_version = 1');
            },
          ),
        );
        addTearDown(db.close);
        expect((await db.annotationsForPage(77)).single.id, 'a1');
        expect(await db.isBookmarked(77), isTrue);
        expect(
          await db.recordPageRead('2026-10-30', 1, DateTime(2026), 5),
          isTrue,
        );
      },
    );
  });
}
