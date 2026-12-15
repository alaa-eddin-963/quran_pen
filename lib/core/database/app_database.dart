import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// One stroke of handwriting. `pointsData` is a [StrokeCodec] blob of
/// page-normalised points; `strokeWidth` is a fraction of the page width.
@TableIndex(name: 'annotations_page', columns: {#pageNumber})
class Annotations extends Table {
  TextColumn get id => text()();
  IntColumn get pageNumber => integer()();
  IntColumn get type => integer()(); // StrokeType.index
  IntColumn get color => integer()(); // ARGB
  RealColumn get strokeWidth => real()();
  IntColumn get seq => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BlobColumn get pointsData => blob()();

  @override
  Set<Column> get primaryKey => {id};
}

class Bookmarks extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get pageNumber => integer().unique()();
  TextColumn get title => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
}

/// One row per local calendar day with any reading. `day` is `yyyy-MM-dd`
/// in the device's timezone *at the time of reading*.
@DataClassName('ReadingDayRow')
class ReadingDays extends Table {
  TextColumn get day => text()();
  IntColumn get pagesRead => integer().withDefault(const Constant(0))();
  IntColumn get goalPages => integer()();
  IntColumn get readingSeconds => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {day};
}

/// Pages counted as read. The (day, page) key makes duplicates impossible.
class PageReads extends Table {
  TextColumn get day => text()();
  IntColumn get pageNumber => integer()();
  DateTimeColumn get readAt => dateTime()();

  @override
  Set<Column> get primaryKey => {day, pageNumber};
}

@DriftDatabase(tables: [Annotations, Bookmarks, ReadingDays, PageReads])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'quran_pen'));

  /// 1: annotations, bookmarks. 2: reading progress (days, page reads).
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(readingDays);
        await m.createTable(pageReads);
      }
    },
  );

  // ---- reading progress -------------------------------------------------

  Future<Set<int>> pagesReadOn(String day) async {
    final rows = await (select(
      pageReads,
    )..where((r) => r.day.equals(day))).get();
    return {for (final r in rows) r.pageNumber};
  }

  Future<List<PageRead>> pageReadsOn(String day) =>
      (select(pageReads)
            ..where((r) => r.day.equals(day))
            ..orderBy([(r) => OrderingTerm.asc(r.readAt)]))
          .get();

  /// Inserts (day, page) if absent and bumps the day's count, atomically.
  Future<bool> recordPageRead(
    String day,
    int page,
    DateTime at,
    int goalPages,
  ) => transaction(() async {
    final exists =
        await (select(pageReads)
              ..where((r) => r.day.equals(day) & r.pageNumber.equals(page)))
            .getSingleOrNull();
    if (exists != null) return false;
    await into(
      pageReads,
    ).insert(PageReadsCompanion.insert(day: day, pageNumber: page, readAt: at));
    await customStatement(
      'INSERT INTO reading_days (day, pages_read, goal_pages, reading_seconds) '
      'VALUES (?, 1, ?, 0) '
      'ON CONFLICT(day) DO UPDATE SET pages_read = pages_read + 1, '
      'goal_pages = excluded.goal_pages',
      [day, goalPages],
    );
    return true;
  });

  Future<void> addReadingSeconds(
    String day,
    int seconds,
    int goalPages,
  ) => customStatement(
    'INSERT INTO reading_days (day, pages_read, goal_pages, reading_seconds) '
    'VALUES (?, 0, ?, ?) '
    'ON CONFLICT(day) DO UPDATE SET '
    'reading_seconds = reading_seconds + excluded.reading_seconds',
    [day, goalPages, seconds],
  ).then((_) => markTablesUpdated({readingDays}));

  /// Updates the goal snapshot of [day] if that day already has a row.
  Future<void> updateDayGoal(String day, int goalPages) =>
      (update(readingDays)..where((d) => d.day.equals(day))).write(
        ReadingDaysCompanion(goalPages: Value(goalPages)),
      );

  Stream<List<ReadingDayRow>> watchReadingDays() =>
      (select(readingDays)..orderBy([(d) => OrderingTerm.asc(d.day)])).watch();

  // ---- annotations ------------------------------------------------------

  Future<List<Annotation>> annotationsForPage(int page) =>
      (select(annotations)
            ..where((a) => a.pageNumber.equals(page))
            ..orderBy([(a) => OrderingTerm.asc(a.seq)]))
          .get();

  Future<void> applyAnnotationChanges({
    required List<AnnotationsCompanion> upserts,
    required List<String> deleteIds,
  }) => transaction(() async {
    if (deleteIds.isNotEmpty) {
      await (delete(annotations)..where((a) => a.id.isIn(deleteIds))).go();
    }
    await batch((b) => b.insertAllOnConflictUpdate(annotations, upserts));
  });

  Future<Set<int>> pagesWithAnnotations() async {
    final q = selectOnly(annotations, distinct: true)
      ..addColumns([annotations.pageNumber]);
    final rows = await q.get();
    return {for (final r in rows) r.read(annotations.pageNumber)!};
  }

  // ---- bookmarks --------------------------------------------------------

  Stream<List<Bookmark>> watchBookmarks() => (select(
    bookmarks,
  )..orderBy([(b) => OrderingTerm.asc(b.pageNumber)])).watch();

  Future<void> addBookmark(int page, String title) => into(bookmarks).insert(
    BookmarksCompanion.insert(
      pageNumber: page,
      title: Value(title),
      createdAt: DateTime.now(),
    ),
    mode: InsertMode.insertOrIgnore,
  );

  Future<void> removeBookmark(int page) =>
      (delete(bookmarks)..where((b) => b.pageNumber.equals(page))).go();

  Future<bool> isBookmarked(int page) async => (await (select(
    bookmarks,
  )..where((b) => b.pageNumber.equals(page))).get()).isNotEmpty;
}

AnnotationsCompanion annotationCompanion({
  required String id,
  required int page,
  required int type,
  required int color,
  required double width,
  required int seq,
  required DateTime createdAt,
  required DateTime updatedAt,
  required Uint8List points,
}) => AnnotationsCompanion.insert(
  id: id,
  pageNumber: page,
  type: type,
  color: color,
  strokeWidth: width,
  seq: seq,
  createdAt: createdAt,
  updatedAt: updatedAt,
  pointsData: points,
);
