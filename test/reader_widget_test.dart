import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_pen/core/constants/quran_metadata.dart';
import 'package:quran_pen/core/database/app_database.dart';
import 'package:quran_pen/core/utilities/page_transform.dart';
import 'package:quran_pen/features/annotation/data/annotation_providers.dart';
import 'package:quran_pen/features/annotation/data/annotation_repository.dart';
import 'package:quran_pen/features/annotation/input/pointer_policy.dart';
import 'package:quran_pen/features/annotation/input/pointer_policy_provider.dart';
import 'package:quran_pen/features/annotation/painter/stroke_painter.dart';
import 'package:quran_pen/features/annotation/presentation/tool_state.dart';
import 'package:quran_pen/features/quran/presentation/reader_screen.dart';
import 'package:quran_pen/features/reading_progress/data/reading_providers.dart';
import 'package:quran_pen/features/reading_progress/domain/reading_day.dart';
import 'package:quran_pen/features/settings/data/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Landscape Galaxy Tab S8+-like logical size.
const _screen = Size(1280, 800);
final _pageSize = fitPageSize(_screen, kPageAspectRatio);
final _pageOrigin = Offset((_screen.width - _pageSize.width) / 2, 0);

Offset onPage(double x, double y) =>
    _pageOrigin + Offset(x * _pageSize.width, y * _pageSize.height);

late AppDatabase db;
late SharedPreferences prefs;

Future<ProviderContainer> pumpReader(
  WidgetTester tester, {
  int page = 10,
  Duration palmGrace = Duration.zero,
}) async {
  tester.view.physicalSize = _screen * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        pointerPolicyProvider.overrideWith(
          (ref) => PointerPolicy(palmGrace: palmGrace),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ReaderScreen(initialPage: page),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(ReaderScreen)));
}

Future<void> stylusLine(WidgetTester tester, Offset from, Offset to) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.stylus);
  await g.down(from);
  for (var i = 1; i <= 10; i++) {
    await g.moveTo(Offset.lerp(from, to, i / 10)!);
    await tester.pump(const Duration(milliseconds: 8));
  }
  await g.up();
  await tester.pump();
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'fingerDrawing': false});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  testWidgets('stylus writes on the page in normalised coordinates and does '
      'not turn the page', (tester) async {
    final c = await pumpReader(tester);
    expect(find.text('10 / 604'), findsOneWidget);

    await stylusLine(tester, onPage(0.2, 0.4), onPage(0.6, 0.4));

    expect(find.text('10 / 604'), findsOneWidget, reason: 'page unchanged');
    final strokes = c.read(pageAnnotationsProvider(10)).strokes;
    expect(strokes, hasLength(1));
    final s = strokes.single;
    expect(s.points.first.x, closeTo(0.2, 0.005));
    expect(s.points.first.y, closeTo(0.4, 0.005));
    expect(s.points.last.x, closeTo(0.6, 0.005));
    await unmount(tester);
  });

  testWidgets('finger swipe turns the page (RTL: left-to-right = next) and '
      'does not draw', (tester) async {
    final c = await pumpReader(tester);
    await tester.dragFrom(const Offset(300, 400), const Offset(700, 0));
    await tester.pumpAndSettle();
    expect(find.text('11 / 604'), findsOneWidget);
    expect(c.read(pageAnnotationsProvider(10)).strokes, isEmpty);
    expect(c.read(pageAnnotationsProvider(11)).strokes, isEmpty);
    expect(c.read(settingsProvider).lastReadPage, 11);
    await unmount(tester);
  });

  testWidgets('finger swipe is ignored while the pen is on the screen '
      '(palm rejection)', (tester) async {
    await pumpReader(tester, palmGrace: const Duration(milliseconds: 700));
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await pen.down(onPage(0.3, 0.5));
    await tester.pump();
    // Palm drags across the screen while the pen is down.
    await tester.dragFrom(const Offset(250, 600), const Offset(700, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await pen.moveTo(onPage(0.5, 0.5));
    await pen.up();
    await tester.pumpAndSettle();
    expect(find.text('10 / 604'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await unmount(tester);
  });

  testWidgets('pinch-zoom then write: ink lands at the right page position', (
    tester,
  ) async {
    final c = await pumpReader(tester);
    // Pinch out around the page centre.
    final center = onPage(0.5, 0.5);
    final f1 = await tester.startGesture(
      center - const Offset(40, 0),
      pointer: 7,
    );
    final f2 = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 8,
    );
    await tester.pump();
    for (var i = 1; i <= 10; i++) {
      await f1.moveTo(center - Offset(40.0 + i * 8, 0));
      await f2.moveTo(center + Offset(40.0 + i * 8, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await f1.up();
    await f2.up();
    await tester.pumpAndSettle();
    expect(find.text('10 / 604'), findsOneWidget);

    // Zoom is 3x around the centre, so the page centre is still at `center`
    // and 30 screen px correspond to 10 unzoomed px.
    final dx = 30 / _pageSize.width / 3;
    await stylusLine(tester, center, center + const Offset(30, 0));
    final s = c.read(pageAnnotationsProvider(10)).strokes.single;
    expect(s.points.first.x, closeTo(0.5, 0.004));
    expect(s.points.first.y, closeTo(0.5, 0.004));
    expect(s.points.last.x - s.points.first.x, closeTo(dx, 0.004));
    await unmount(tester);
  });

  testWidgets('write, close, reopen: annotation restored at the same place', (
    tester,
  ) async {
    var c = await pumpReader(tester, page: 77);
    await stylusLine(tester, onPage(0.25, 0.3), onPage(0.75, 0.3));
    c.read(toolProvider.notifier).select(Tool.highlighter);
    await stylusLine(tester, onPage(0.2, 0.6), onPage(0.8, 0.6));
    final before = c.read(pageAnnotationsProvider(77)).strokes;
    expect(before, hasLength(2));
    await tester.runAsync(() => c.read(annotationWriteBehindProvider).flush());
    await unmount(tester); // "close the app": providers are disposed

    final stored = await tester.runAsync(
      () => AnnotationRepository(db).load(77),
    );
    expect(stored, hasLength(2));

    c = await pumpReader(tester, page: 77); // fresh ProviderScope
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    final after = c.read(pageAnnotationsProvider(77)).strokes;
    expect(after.map((s) => s.id), before.map((s) => s.id));
    for (var i = 0; i < after.length; i++) {
      expect(after[i].type, before[i].type);
      expect(after[i].points.length, before[i].points.length);
      expect(after[i].points.first.x, closeTo(before[i].points.first.x, 1e-6));
      expect(after[i].points.first.y, closeTo(before[i].points.first.y, 1e-6));
    }
    await unmount(tester);
  });

  testWidgets('rotation: existing ink keeps its page position and new ink '
      'is normalised against the new page box', (tester) async {
    final c = await pumpReader(tester);
    await stylusLine(tester, onPage(0.2, 0.4), onPage(0.6, 0.4));
    final before = c.read(pageAnnotationsProvider(10)).strokes.single;

    // Rotate to portrait.
    const portrait = Size(800, 1280);
    tester.view.physicalSize = portrait * 2;
    await tester.pumpAndSettle();
    final pSize = fitPageSize(portrait, kPageAspectRatio);
    final pOrigin = Offset(0, (portrait.height - pSize.height) / 2);
    Offset onPortrait(double x, double y) =>
        pOrigin + Offset(x * pSize.width, y * pSize.height);

    expect(
      identical(c.read(pageAnnotationsProvider(10)).strokes.single, before),
      isTrue,
      reason: 'stored data is resolution independent; nothing is rewritten',
    );
    await stylusLine(tester, onPortrait(0.2, 0.5), onPortrait(0.6, 0.5));
    final s = c.read(pageAnnotationsProvider(10)).strokes.last;
    expect(s.points.first.x, closeTo(0.2, 0.005));
    expect(s.points.first.y, closeTo(0.5, 0.005));
    await unmount(tester);
  });

  testWidgets('lasso selects a stroke and moves it; undo restores it', (
    tester,
  ) async {
    final c = await pumpReader(tester);
    await stylusLine(tester, onPage(0.3, 0.4), onPage(0.5, 0.4));
    c.read(toolProvider.notifier).select(Tool.lasso);
    await tester.pump();

    // Draw a lasso around the stroke.
    final g = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await g.down(onPage(0.25, 0.35));
    for (final p in [(0.55, 0.35), (0.55, 0.45), (0.25, 0.45), (0.25, 0.36)]) {
      await g.moveTo(onPage(p.$1, p.$2));
      await tester.pump();
    }
    await g.up();
    await tester.pump();
    expect(c.read(lassoSelectionProvider)?.ids, hasLength(1));
    expect(find.byTooltip('حذف المحدد'), findsOneWidget);

    // Drag the selection 0.1 page widths to the right.
    final m = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await m.down(onPage(0.4, 0.4));
    await m.moveTo(onPage(0.45, 0.4));
    await m.moveTo(onPage(0.5, 0.4));
    await m.up();
    await tester.pump();
    final moved = c.read(pageAnnotationsProvider(10)).strokes.single;
    expect(moved.points.first.x, closeTo(0.4, 0.005));

    await tester.tap(find.byTooltip('تراجع'));
    await tester.pump();
    final restored = c.read(pageAnnotationsProvider(10)).strokes.single;
    expect(restored.points.first.x, closeTo(0.3, 0.005));

    await tester.tap(find.byTooltip('حذف المحدد'));
    await tester.pump();
    expect(c.read(pageAnnotationsProvider(10)).strokes, isEmpty);
    await unmount(tester);
  });

  group('page turning', () {
    double pixels(WidgetTester tester) => tester
        .widget<PageView>(find.byType(PageView))
        .controller!
        .position
        .pixels;

    Future<void> pinchTo3x(WidgetTester tester) async {
      final center = onPage(0.5, 0.5);
      final f1 = await tester.startGesture(
        center - const Offset(40, 0),
        pointer: 21,
      );
      final f2 = await tester.startGesture(
        center + const Offset(40, 0),
        pointer: 22,
      );
      for (var i = 1; i <= 10; i++) {
        await f1.moveTo(center - Offset(40.0 + i * 8, 0));
        await f2.moveTo(center + Offset(40.0 + i * 8, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await f1.up();
      await f2.up();
      await tester.pumpAndSettle();
    }

    testWidgets('the page follows the finger from the first pixel '
        '(no jump after the touch slop)', (tester) async {
      await pumpReader(tester);
      final start = pixels(tester);
      final g = await tester.startGesture(const Offset(400, 400));
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(Offset(400.0 + i * 10, 400));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // RTL: dragging right moves towards the next page (pixels grow).
      expect(pixels(tester) - start, closeTo(100, 0.5));
      await g.up();
      await tester.pumpAndSettle();
      expect(
        find.text('10 / 604'),
        findsOneWidget,
        reason: 'short drag snaps back',
      );
      await unmount(tester);
    });

    testWidgets('stacked transition: the lower page stays put while the next '
        'one slides over it', (tester) async {
      await pumpReader(tester);
      final before = tester.getCenter(find.byKey(const ValueKey(10)));
      final g = await tester.startGesture(const Offset(300, 400));
      for (var i = 1; i <= 20; i++) {
        await g.moveTo(Offset(300.0 + i * 10, 400));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final current = tester.getCenter(find.byKey(const ValueKey(10)));
      final next = tester.getCenter(find.byKey(const ValueKey(11)));
      expect(
        (current - before).distance,
        lessThan(1),
        reason: 'page 10 static',
      );
      // Page 11 enters from the left (RTL) and has moved 200 px.
      expect(next.dx, closeTo(before.dx - _screen.width + 200, 1));
      await g.up();
      await tester.pumpAndSettle();
      await unmount(tester);
    });

    testWidgets('slide transition: both pages move with the finger', (
      tester,
    ) async {
      await prefs.setInt('pageTransition', PageTransitionStyle.slide.index);
      await pumpReader(tester);
      final before = tester.getCenter(find.byKey(const ValueKey(10)));
      final g = await tester.startGesture(const Offset(300, 400));
      for (var i = 1; i <= 20; i++) {
        await g.moveTo(Offset(300.0 + i * 10, 400));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final current = tester.getCenter(find.byKey(const ValueKey(10)));
      expect(current.dx - before.dx, closeTo(200, 1));
      await g.up();
      await tester.pumpAndSettle();
      await unmount(tester);
    });

    testWidgets('on a zoomed page, dragging on past the edge turns the page', (
      tester,
    ) async {
      await pumpReader(tester);
      await pinchTo3x(tester);
      final g = await tester.startGesture(const Offset(300, 400));
      for (var i = 1; i <= 40; i++) {
        await g.moveTo(Offset(300.0 + i * 25, 400));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pumpAndSettle();
      expect(find.text('11 / 604'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('on a zoomed page, a vertical pan with sideways wobble does '
        'not turn the page', (tester) async {
      await pumpReader(tester);
      await pinchTo3x(tester);
      final g = await tester.startGesture(const Offset(640, 200));
      for (var i = 1; i <= 30; i++) {
        // 15 px down per step, alternating 6 px left/right.
        await g.moveTo(
          Offset(640.0 + (i.isEven ? 6 : -6) + i * 1.5, 200.0 + i * 15),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pumpAndSettle();
      expect(find.text('10 / 604'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('last read page is saved once the page has settled', (
      tester,
    ) async {
      final c = await pumpReader(tester);
      await tester.tap(find.byTooltip('الصفحة التالية'));
      await tester.pumpAndSettle();
      expect(find.text('11 / 604'), findsOneWidget);
      expect(c.read(settingsProvider).lastReadPage, 11);
      expect(prefs.getInt('lastReadPage'), 11);
      await unmount(tester);
    });
  });

  testWidgets('reading progress: a page read for 20 s counts; pages swiped '
      'past quickly do not; annotations unaffected', (tester) async {
    final c = await pumpReader(tester);
    final today = dayKey(DateTime.now());
    Future<Set<int>> read() async =>
        (await tester.runAsync(() => db.pagesReadOn(today)))!;

    await tester.pump(const Duration(seconds: 21));
    await tester.runAsync(() => c.read(readingTrackerProvider).idle);
    expect(await read(), {10});

    // Flick through pages 11 and 12 quickly, then rest on 13.
    for (var i = 0; i < 3; i++) {
      await tester.dragFrom(const Offset(300, 400), const Offset(700, 0));
      await tester.pumpAndSettle();
    }
    expect(find.text('13 / 604'), findsOneWidget);
    await tester.pump(const Duration(seconds: 21));
    await tester.runAsync(() => c.read(readingTrackerProvider).idle);
    expect(await read(), {10, 13});

    // Writing still works while tracking runs.
    await stylusLine(tester, onPage(0.2, 0.4), onPage(0.6, 0.4));
    expect(c.read(pageAnnotationsProvider(13)).strokes, hasLength(1));
    await unmount(tester);
  });

  testWidgets('a page synced from another device is offered, not forced, and '
      'a touch that snaps back does not overwrite it', (tester) async {
    final c = await pumpReader(tester);
    c
        .read(settingsProvider.notifier)
        .setSyncedPosition(21, DateTime.now());
    await tester.pumpAndSettle();
    expect(find.text('10 / 604'), findsOneWidget, reason: 'not turned');
    expect(find.text('وصلت على جهاز آخر إلى صفحة 21'), findsOneWidget);

    await tester.dragFrom(const Offset(400, 400), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(c.read(settingsProvider).lastReadPage, 21);

    await tester.tap(find.text('انتقال'));
    await tester.pumpAndSettle();
    expect(find.text('21 / 604'), findsOneWidget);
    await unmount(tester);
  });

  group('temporary marker (تحديد حر)', () {
    List<TempMark> marks(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<OverlayPainter>()
        .expand((p) => p.model.marks)
        .toList();

    testWidgets('marks stay 5 s, fade out, and are never saved', (
      tester,
    ) async {
      final c = await pumpReader(tester);
      c.read(toolProvider.notifier).select(Tool.marker);
      await tester.pump();
      await stylusLine(tester, onPage(0.2, 0.4), onPage(0.6, 0.4));

      expect(marks(tester), hasLength(1));
      expect(marks(tester).single.opacity, 1);
      expect(
        c.read(pageAnnotationsProvider(10)).strokes,
        isEmpty,
        reason: 'not part of the saved annotations',
      );
      expect(
        c.read(pageAnnotationsProvider(10)).canUndo,
        isFalse,
        reason: 'not part of undo history',
      );

      await tester.pump(const Duration(milliseconds: 4900));
      expect(marks(tester).single.opacity, 1, reason: 'fully visible for 5 s');
      // An animation's first frame is always progress 0, so give the fade
      // a frame to start and then let 0.3 s of it run.
      await tester.pump(const Duration(milliseconds: 200)); // timer fires
      await tester.pump(const Duration(milliseconds: 300)); // mid-fade
      expect(marks(tester).single.opacity, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(marks(tester), isEmpty);

      await tester.runAsync(
        () => c.read(annotationWriteBehindProvider).flush(),
      );
      final stored = await tester.runAsync(() => db.annotationsForPage(10));
      expect(stored, isEmpty);
      await unmount(tester);
    });

    testWidgets('custom duration, weight and colour', (tester) async {
      await prefs.setInt('markerSeconds', 2);
      await prefs.setDouble('markerSize', 12);
      await prefs.setInt('markerColor', 0xFF1565C0);
      final c = await pumpReader(tester);
      c.read(toolProvider.notifier).select(Tool.marker);
      await tester.pump();
      await stylusLine(tester, onPage(0.2, 0.4), onPage(0.6, 0.4));
      final s = marks(tester).single.stroke;
      expect(s.width, closeTo(0.012, 1e-9));
      expect(s.color, 0xFF1565C0);
      expect(
        s.points.every((p) => p.pressure == kNeutralPressure),
        isTrue,
        reason: 'even line regardless of pen pressure',
      );
      await tester.pump(const Duration(milliseconds: 1900));
      expect(marks(tester), hasLength(1));
      await tester.pump(const Duration(milliseconds: 200)); // timer fires
      await tester.pumpAndSettle(); // 0.6 s fade
      expect(marks(tester), isEmpty);
      await unmount(tester);
    });

    testWidgets('each mark has its own timer; pen ink is unaffected', (
      tester,
    ) async {
      final c = await pumpReader(tester);
      await stylusLine(tester, onPage(0.2, 0.2), onPage(0.6, 0.2)); // pen
      c.read(toolProvider.notifier).select(Tool.marker);
      await tester.pump();
      await stylusLine(tester, onPage(0.2, 0.4), onPage(0.6, 0.4));
      await tester.pump(const Duration(seconds: 3));
      await stylusLine(tester, onPage(0.2, 0.6), onPage(0.6, 0.6));
      expect(marks(tester), hasLength(2));
      await tester.pump(const Duration(milliseconds: 2100)); // 1st fades
      await tester.pump(const Duration(milliseconds: 700)); // 1st gone
      expect(marks(tester), hasLength(1));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(marks(tester), isEmpty);
      expect(c.read(pageAnnotationsProvider(10)).strokes, hasLength(1));
      await unmount(tester);
    });

    testWidgets('toolbar: marker has colour, weight and time controls; the '
        'lasso is now "تحديد ونقل"', (tester) async {
      await pumpReader(tester);
      expect(find.byTooltip('تحديد ونقل'), findsOneWidget);
      await tester.tap(find.byTooltip('تحديد حر (يختفي تلقائياً)'));
      await tester.pump();
      expect(find.byTooltip('اللون'), findsOneWidget);
      await tester.tap(find.byTooltip('السماكة'));
      await tester.pumpAndSettle();
      expect(find.text('يختفي بعد 5 ث'), findsOneWidget);
      await unmount(tester);
    });
  });

  testWidgets('toolbar undo / redo and eraser via S Pen eraser end', (
    tester,
  ) async {
    final c = await pumpReader(tester);
    await stylusLine(tester, onPage(0.2, 0.4), onPage(0.6, 0.4));
    expect(c.read(pageAnnotationsProvider(10)).strokes, hasLength(1));

    await tester.tap(find.byTooltip('تراجع'));
    await tester.pump();
    expect(c.read(pageAnnotationsProvider(10)).strokes, isEmpty);
    await tester.tap(find.byTooltip('إعادة'));
    await tester.pump();
    expect(c.read(pageAnnotationsProvider(10)).strokes, hasLength(1));

    // Inverted stylus (eraser end) erases even though the pen tool is active.
    final g = await tester.createGesture(
      kind: PointerDeviceKind.invertedStylus,
    );
    await g.down(onPage(0.4, 0.35));
    await g.moveTo(onPage(0.4, 0.45));
    await g.up();
    await tester.pump();
    final pieces = c.read(pageAnnotationsProvider(10)).strokes;
    expect(pieces, hasLength(2), reason: 'partial eraser splits the line');

    await tester.tap(find.byTooltip('تراجع'));
    await tester.pump();
    expect(c.read(pageAnnotationsProvider(10)).strokes, hasLength(1));
    await unmount(tester);
  });
}
