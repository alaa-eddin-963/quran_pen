import '../../../core/database/app_database.dart';
import '../domain/reading_day.dart';
import '../domain/reading_tracker.dart';

/// Drift-backed storage for reading progress (same SQLite file as the
/// annotations, schema v2).
class ReadingRepository implements ReadingStore {
  ReadingRepository(this._db);
  final AppDatabase _db;

  @override
  Future<Set<int>> pagesReadOn(String day) => _db.pagesReadOn(day);

  @override
  Future<bool> recordPage(String day, int page, DateTime at, int goalPages) =>
      _db.recordPageRead(day, page, at, goalPages);

  @override
  Future<void> addReadingSeconds(String day, int seconds, int goalPages) =>
      _db.addReadingSeconds(day, seconds, goalPages);

  Future<void> updateDayGoal(String day, int goalPages) =>
      _db.updateDayGoal(day, goalPages);

  Future<List<PageRead>> pageReadsOn(String day) => _db.pageReadsOn(day);

  Stream<List<ReadingDay>> watchDays() => _db.watchReadingDays().map(
    (rows) => [
      for (final r in rows)
        ReadingDay(
          day: r.day,
          pagesRead: r.pagesRead,
          goalPages: r.goalPages,
          readingSeconds: r.readingSeconds,
        ),
    ],
  );
}
