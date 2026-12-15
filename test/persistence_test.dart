import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_pen/core/database/app_database.dart';
import 'package:quran_pen/features/annotation/data/annotation_providers.dart';
import 'package:quran_pen/features/annotation/data/annotation_repository.dart';
import 'package:quran_pen/features/annotation/domain/annotation_history.dart';
import 'package:quran_pen/features/annotation/domain/stroke.dart';

Stroke stroke(String id, double y, {int seq = 1}) {
  final t = DateTime(2026, 5, 1);
  return Stroke(
    id: id,
    type: StrokeType.highlighter,
    color: 0xFFFFD54F,
    width: 0.028,
    points: [
      for (var i = 0; i < 20; i++) StrokePoint(0.1 + i * 0.03, y, i / 20),
    ],
    createdAt: t,
    updatedAt: t,
    seq: seq,
  );
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('repository round-trips strokes per page', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = AnnotationRepository(db);
    await repo.write([
      PendingStroke(5, stroke('a', 0.25)),
      PendingStroke(6, stroke('b', 0.5)),
    ], []);

    final p5 = await repo.load(5);
    expect(p5.single.id, 'a');
    expect(p5.single.type, StrokeType.highlighter);
    expect(p5.single.width, closeTo(0.028, 1e-9));
    expect(p5.single.points.length, 20);
    expect(p5.single.points[3].x, closeTo(0.19, 1e-6));
    expect(p5.single.points[3].y, closeTo(0.25, 1e-6));
    expect(await db.pagesWithAnnotations(), {5, 6});

    await repo.write([], ['a']);
    expect(await repo.load(5), isEmpty);
  });

  test('write-behind coalesces changes and flushes them', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final wb = AnnotationWriteBehind(
      AnnotationRepository(db),
      delay: const Duration(hours: 1),
    );
    final a = stroke('a', 0.1);
    wb.enqueue(1, StrokeChange([a], const []));
    wb.enqueue(1, StrokeChange([stroke('b', 0.2)], const []));
    wb.enqueue(1, const StrokeChange([], ['b'])); // added then removed
    expect(wb.hasPending, isTrue);
    await wb.flush();
    expect(wb.hasPending, isFalse);
    final rows = await AnnotationRepository(db).load(1);
    expect(rows.map((s) => s.id), ['a']);
  });

  test('annotations survive an app restart (new container, same database '
      'file contents)', () async {
    // Simulate "close the app, reopen it" by sharing one in-memory SQLite
    // connection between two independent provider containers.
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    var container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    final n = container.read(pageAnnotationsProvider(42).notifier);
    container.read(pageAnnotationsProvider(42));
    await Future<void>.delayed(Duration.zero); // initial load
    n.addStroke(stroke('pen1', 0.4));
    n.addStroke(stroke('pen2', 0.6, seq: 2));
    n.undo(); // pen2 must not be persisted
    await container.read(annotationWriteBehindProvider).flush();
    container.dispose();

    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    container.read(pageAnnotationsProvider(42));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final restored = container.read(pageAnnotationsProvider(42)).strokes;
    expect(restored.map((s) => s.id), ['pen1']);
    expect(restored.single.points.first.x, closeTo(0.1, 1e-6));
    expect(restored.single.points.first.y, closeTo(0.4, 1e-6));
  });

  test('bookmarks', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.addBookmark(10, 'x');
    await db.addBookmark(10, 'dup ignored');
    await db.addBookmark(3, 'y');
    expect((await db.watchBookmarks().first).map((b) => b.pageNumber), [3, 10]);
    expect(await db.isBookmarked(10), isTrue);
    await db.removeBookmark(10);
    expect(await db.isBookmarked(10), isFalse);
  });
}
