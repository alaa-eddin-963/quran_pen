import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utilities/page_transform.dart';
import '../../settings/data/app_settings.dart';
import '../data/annotation_providers.dart';
import '../domain/annotation_history.dart';
import '../domain/eraser.dart';
import '../domain/geometry.dart';
import '../domain/stroke.dart';
import '../input/pointer_policy.dart';
import '../input/pointer_policy_provider.dart';
import '../painter/stroke_painter.dart';
import 'tool_state.dart';

enum _Session { none, ink, erase, lasso, move, resize }

/// The transparent annotation layer that sits above one Quran page.
///
/// It must be placed *inside* the viewer's zoom transform and be exactly the
/// size of the page box, so pointer positions arrive in page-box pixels and
/// are normalised with [PageTransform] before anything is stored.
class AnnotationLayer extends ConsumerStatefulWidget {
  const AnnotationLayer({super.key, required this.page, required this.zoom});

  final int page;

  /// Current viewer scale (for zoom-independent selection chrome and
  /// hit-slop).
  final ValueListenable<double> zoom;

  @override
  ConsumerState<AnnotationLayer> createState() => _AnnotationLayerState();
}

class _AnnotationLayerState extends ConsumerState<AnnotationLayer>
    with TickerProviderStateMixin {
  final _working = ValueNotifier<List<Stroke>?>(null);
  final _overlay = OverlayModel();

  Size _size = Size.zero;
  PageTransform get _pt => PageTransform(_size);
  double get _hw => _size.height / _size.width;

  _Session _session = _Session.none;
  int? _pointer;
  PointerDeviceKind _pointerKind = PointerDeviceKind.unknown;
  Tool _activeTool = Tool.pen;

  // ink
  List<StrokePoint> _points = [];
  Offset _lastLocal = Offset.zero;

  // erase / transform
  List<Stroke> _before = const [];
  Offset _lastErasePage = Offset.zero;

  // lasso transform
  Rect _fromRect = Rect.zero;
  Offset _grabPage = Offset.zero;
  Offset _anchor = Offset.zero;
  Offset _handle = Offset.zero;
  Set<String> _selIds = const {};

  PageAnnotationsNotifier get _notifier =>
      ref.read(pageAnnotationsProvider(widget.page).notifier);
  AnnotationHistory get _history =>
      ref.read(pageAnnotationsProvider(widget.page));
  PointerPolicy get _policy => ref.read(pointerPolicyProvider);

  @override
  void dispose() {
    for (final t in _markTimers) {
      t.cancel();
    }
    for (final f in _markFades) {
      f.dispose();
    }
    _working.dispose();
    _overlay.dispose();
    super.dispose();
  }

  // --------------------------------------------------------------------
  // pointer handling

  void _onDown(PointerDownEvent e) {
    _policy.observe(e);
    if (_pointer != null) {
      // A second finger while drawing with a finger means the user is
      // pinching (or a palm landed): abandon the finger stroke.
      if (e.kind == PointerDeviceKind.touch &&
          _pointerKind == PointerDeviceKind.touch) {
        _onCancel(PointerCancelEvent(pointer: _pointer!, kind: _pointerKind));
      }
      return;
    }
    if (!_policy.canDraw(e.kind)) return;
    _pointerKind = e.kind;
    if (!ref.read(settingsProvider).annotationsVisible) return;

    var tool = ref.read(toolProvider).tool;
    final eraserHardware =
        e.kind == PointerDeviceKind.invertedStylus ||
        (PointerPolicy.isStylus(e.kind) &&
            (e.buttons & kPrimaryStylusButton) != 0);
    if (eraserHardware) tool = Tool.eraser;
    if (tool == Tool.none) return;

    _pointer = e.pointer;
    _activeTool = tool;
    final settings = ref.read(settingsProvider);
    final page = _pt.toPage(e.localPosition);

    switch (tool) {
      case Tool.pen:
      case Tool.highlighter:
      case Tool.marker:
        _session = _Session.ink;
        _lastLocal = e.localPosition;
        _points = [
          StrokePoint(
            page.dx,
            page.dy,
            PointerPolicy.pressureOf(e, enabled: _usesPressure(settings)),
          ),
        ];
        _overlay.live = _buildStroke(settings);
        _overlay.changed();
      case Tool.eraser:
        _session = _Session.erase;
        _before = _history.strokes;
        _lastErasePage = page;
        _working.value = _before;
        _eraseAt(page, settings);
      case Tool.lasso:
        _beginLasso(page);
      case Tool.none:
        break;
    }
  }

  void _onMove(PointerMoveEvent e) {
    _policy.observe(e);
    if (e.pointer != _pointer) return;
    final settings = ref.read(settingsProvider);
    final page = _pt.toPage(e.localPosition);
    switch (_session) {
      case _Session.ink:
        if ((e.localPosition - _lastLocal).distance < 0.6) return;
        _lastLocal = e.localPosition;
        _points.add(
          StrokePoint(
            page.dx,
            page.dy,
            PointerPolicy.pressureOf(e, enabled: _usesPressure(settings)),
          ),
        );
        _overlay.live = _buildStroke(settings);
        _overlay.changed();
      case _Session.erase:
        _eraseSegment(_lastErasePage, page, settings);
        _lastErasePage = page;
      case _Session.lasso:
        _overlay.lasso = [..._overlay.lasso, page];
        _overlay.changed();
      case _Session.move:
        _applyMove(page);
      case _Session.resize:
        _applyResize(page);
      case _Session.none:
        break;
    }
  }

  void _onUp(PointerUpEvent e) {
    _policy.observe(e);
    if (e.pointer != _pointer) return;
    switch (_session) {
      case _Session.ink:
        _finishInk();
      case _Session.erase:
      case _Session.move:
      case _Session.resize:
        _commitWorking();
      case _Session.lasso:
        _finishLasso();
      case _Session.none:
        break;
    }
    _endSession();
  }

  void _onCancel(PointerCancelEvent e) {
    _policy.observe(e);
    if (e.pointer != _pointer) return;
    // Android cancels palm contacts / gestures taken over by the system:
    // throw away the unfinished edit instead of committing garbage.
    _working.value = null;
    _overlay
      ..live = null
      ..lasso = const []
      ..eraserCenter = null;
    _syncSelection();
    _endSession();
  }

  void _onHover(PointerHoverEvent e) {
    _policy.observe(e);
    final tool = ref.read(toolProvider).tool;
    if (!PointerPolicy.isStylus(e.kind) && e.kind != PointerDeviceKind.mouse) {
      return;
    }
    final s = ref.read(settingsProvider);
    if (tool == Tool.eraser || tool == Tool.highlighter) {
      _overlay
        ..eraserCenter = _pt.toPage(e.localPosition)
        ..eraserRadius =
            (tool == Tool.eraser ? s.eraserSize : s.highlighterSize) / 1000 / 2
        ..eraserColor = tool == Tool.highlighter
            ? Color(s.highlighterColor)
            : null;
      _overlay.changed();
    } else if (_overlay.eraserCenter != null) {
      _overlay.eraserCenter = null;
      _overlay.changed();
    }
  }

  void _endSession() {
    _session = _Session.none;
    _pointer = null;
    _overlay.live = null;
    _overlay.lasso = const [];
    _overlay.eraserCenter = null;
    _overlay.changed();
  }

  // --------------------------------------------------------------------
  // ink

  /// The temporary marker draws an even line, like Samsung Notes'
  /// self-erasing pen; pen strokes follow the pressure setting.
  bool _usesPressure(AppSettings s) =>
      s.pressureSensitive && _activeTool != Tool.marker;

  Stroke _buildStroke(AppSettings s) {
    final now = DateTime.now();
    final (type, color, size) = switch (_activeTool) {
      Tool.highlighter => (
        StrokeType.highlighter,
        s.highlighterColor,
        s.highlighterSize,
      ),
      Tool.marker => (StrokeType.pen, s.markerColor, s.markerSize),
      _ => (StrokeType.pen, s.penColor, s.penSize),
    };
    return Stroke(
      id: 'live',
      type: type,
      color: color,
      width: size / 1000,
      points: _points, // shared mutable list; copied on commit
      createdAt: now,
      updatedAt: now,
      seq: 0,
    );
  }

  void _finishInk() {
    if (_points.isEmpty) return;
    final settings = ref.read(settingsProvider);
    final base = _buildStroke(settings);
    final now = DateTime.now();
    final stroke = Stroke(
      id: newStrokeId(),
      type: base.type,
      color: base.color,
      width: base.width,
      points: List.unmodifiable(_points),
      createdAt: now,
      updatedAt: now,
      seq: _notifier.nextSeq,
    );
    _points = [];
    if (_activeTool == Tool.marker) {
      _addMark(stroke, Duration(seconds: settings.markerSeconds));
    } else {
      _notifier.addStroke(stroke);
    }
  }

  // --------------------------------------------------------------------
  // temporary marker (تحديد حر)

  final List<Timer> _markTimers = [];
  final List<AnimationController> _markFades = [];
  static const _fadeDuration = Duration(milliseconds: 600);

  /// Shows [stroke] for [stay], then fades it out and removes it. Marks live
  /// only in this page's overlay: no storage, no undo history.
  void _addMark(Stroke stroke, Duration stay) {
    final mark = TempMark(stroke);
    _overlay.marks.add(mark);
    _overlay.changed();
    late final Timer timer;
    timer = Timer(stay, () {
      _markTimers.remove(timer);
      if (!mounted) return;
      final fade = AnimationController(vsync: this, duration: _fadeDuration);
      _markFades.add(fade);
      fade
        ..addListener(() {
          mark.opacity = 1 - fade.value;
          _overlay.changed();
        })
        ..addStatusListener((status) {
          if (status != AnimationStatus.completed) return;
          _overlay.marks.remove(mark);
          _overlay.changed();
          _markFades.remove(fade);
          fade.dispose();
        })
        ..forward();
    });
    _markTimers.add(timer);
  }

  // --------------------------------------------------------------------
  // eraser

  void _eraseSegment(Offset from, Offset to, AppSettings s) {
    // Step along the movement so fast strokes don't skip over thin lines.
    final radius = s.eraserSize / 1000 / 2;
    final a = toMetric(from, _hw), b = toMetric(to, _hw);
    final steps = math.max(1, ((b - a).distance / (radius / 2)).ceil());
    for (var i = 1; i <= steps; i++) {
      _eraseAt(Offset.lerp(from, to, i / steps)!, s);
    }
  }

  void _eraseAt(Offset page, AppSettings s) {
    final radius = s.eraserSize / 1000 / 2;
    final current = _working.value ?? _before;
    final next = eraseAt(current, page, radius, _hw, s.eraserMode, newStrokeId);
    if (!identical(next, current)) _working.value = next;
    _overlay
      ..eraserCenter = page
      ..eraserRadius = radius
      ..eraserColor = null;
    _overlay.changed();
  }

  void _commitWorking() {
    final work = _working.value;
    if (work != null) {
      final op = StrokeOp.diff(_before, work);
      _notifier.applyOp(op);
    }
    // Committed strokes now come from the provider; drop the working copy
    // only after state has been updated so there is no one-frame flicker.
    _working.value = null;
  }

  // --------------------------------------------------------------------
  // lasso

  Rect? _selectionRect() {
    final sel = ref.read(lassoSelectionProvider);
    if (sel == null || sel.page != widget.page) return null;
    return unionBounds(_history.strokes.where((s) => sel.ids.contains(s.id)));
  }

  void _syncSelection() {
    final r = ref.read(toolProvider).tool == Tool.lasso
        ? _selectionRect()
        : null;
    if (r != _overlay.selection) {
      _overlay.selection = r;
      _overlay.changed();
    }
  }

  void _beginLasso(Offset page) {
    final rect = _selectionRect();
    final zoom = widget.zoom.value;
    if (rect != null) {
      final pad =
          6 / zoom / _size.width; // matches painter inflate (width units)
      final hitR = 22 / zoom / _size.width;
      final corners = {
        rect.topLeft: rect.bottomRight,
        rect.topRight: rect.bottomLeft,
        rect.bottomLeft: rect.topRight,
        rect.bottomRight: rect.topLeft,
      };
      for (final entry in corners.entries) {
        final c = entry.key;
        final cx = c.dx + (c.dx == rect.left ? -pad : pad);
        final cy = c.dy + (c.dy == rect.top ? -pad / _hw : pad / _hw);
        if ((toMetric(page, _hw) - toMetric(Offset(cx, cy), _hw)).distance <=
            hitR) {
          _startTransform(_Session.resize, rect, page);
          _handle = c;
          _anchor = entry.value;
          return;
        }
      }
      final padded = rect.inflate(pad);
      if (padded.contains(page)) {
        _startTransform(_Session.move, rect, page);
        return;
      }
    }
    ref.read(lassoSelectionProvider.notifier).clear();
    _session = _Session.lasso;
    _overlay
      ..selection = null
      ..lasso = [page];
    _overlay.changed();
  }

  void _startTransform(_Session kind, Rect rect, Offset page) {
    final sel = ref.read(lassoSelectionProvider)!;
    _session = kind;
    _selIds = sel.ids;
    _before = _history.strokes;
    _fromRect = rect;
    _grabPage = page;
    _working.value = _before;
  }

  void _applyMove(Offset page) {
    final d = page - _grabPage;
    _setTransformed(_fromRect.shift(d));
  }

  void _applyResize(Offset page) {
    final v0 = toMetric(_handle, _hw) - toMetric(_anchor, _hw);
    final v = toMetric(page, _hw) - toMetric(_anchor, _hw);
    final len2 = v0.dx * v0.dx + v0.dy * v0.dy;
    if (len2 == 0) return;
    final s = math.max(0.1, (v.dx * v0.dx + v.dy * v0.dy) / len2);
    Offset sc(Offset p) => _anchor + (p - _anchor) * s;
    _setTransformed(
      Rect.fromPoints(sc(_fromRect.topLeft), sc(_fromRect.bottomRight)),
    );
  }

  void _setTransformed(Rect to) {
    final now = DateTime.now();
    _working.value = [
      for (final s in _before)
        _selIds.contains(s.id) ? transformStroke(s, _fromRect, to, now) : s,
    ];
    _overlay.selection = to;
    _overlay.changed();
  }

  void _finishLasso() {
    final poly = _overlay.lasso;
    final picked = poly.length >= 3
        ? strokesInLasso(_history.strokes, poly, _hw)
        : <Stroke>[];
    ref.read(lassoSelectionProvider.notifier).set(widget.page, {
      for (final s in picked) s.id,
    });
    // Selection rect is painted by _syncSelection() on the next build.
  }

  // --------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(pageAnnotationsProvider(widget.page));
    final visible = ref.watch(
      settingsProvider.select((s) => s.annotationsVisible),
    );
    final accent = Theme.of(context).colorScheme.primary;
    ref.listen(toolProvider.select((t) => t.tool), (_, _) {
      if (ref.read(toolProvider).tool != Tool.lasso) {
        ref.read(lassoSelectionProvider.notifier).clear();
      }
      _syncSelection();
    });
    ref.listen(lassoSelectionProvider, (_, _) => _syncSelection());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _session == _Session.none) _syncSelection();
    });

    return LayoutBuilder(
      builder: (context, c) {
        _size = c.biggest;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          onPointerHover: _onHover,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: CommittedStrokesPainter(
                    strokes: history.strokes,
                    working: _working,
                    visible: visible,
                  ),
                ),
              ),
              RepaintBoundary(
                child: ValueListenableBuilder<double>(
                  valueListenable: widget.zoom,
                  builder: (_, z, _) => CustomPaint(
                    painter: OverlayPainter(
                      model: _overlay,
                      accent: accent,
                      zoom: z,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
