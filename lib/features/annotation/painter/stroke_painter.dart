import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../domain/stroke.dart';

const double kHighlighterOpacity = 0.38;

/// Pen width multiplier for a pressure in 0..1 (0.5 == nominal width).
double pressureScale(double pressure) => 0.5 + pressure;

/// Draws one stroke in page-box pixel coordinates.
void paintStroke(Canvas canvas, Size size, Stroke s) {
  final pts = s.points;
  if (pts.isEmpty) return;
  final px = [for (final p in pts) Offset(p.x * size.width, p.y * size.height)];
  final base = s.width * size.width;

  if (s.type == StrokeType.highlighter) {
    final paint = Paint()
      ..color = Color(s.color).withValues(alpha: kHighlighterOpacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = base
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    if (px.length == 1) {
      canvas.drawCircle(px[0], base / 2, paint..style = PaintingStyle.fill);
    } else {
      // A single path avoids darker overlaps where the stroke crosses itself.
      canvas.drawPath(smoothPath(px), paint);
    }
    return;
  }

  final paint = Paint()
    ..color = Color(s.color)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  if (px.length == 1) {
    canvas.drawCircle(
      px[0],
      base * pressureScale(pts[0].pressure) / 2,
      paint..style = PaintingStyle.fill,
    );
    return;
  }

  final uniform = pts.every((p) => p.pressure == pts.first.pressure);
  if (uniform) {
    paint.strokeWidth = base * pressureScale(pts.first.pressure);
    canvas.drawPath(smoothPath(px), paint);
    return;
  }

  // Pressure-sensitive: one quadratic segment per sample, each with its own
  // width, joined at midpoints for a smooth outline.
  var from = px.first;
  for (var i = 1; i < px.length; i++) {
    final isLast = i == px.length - 1;
    final to = isLast ? px[i] : (px[i] + px[i + 1]) / 2;
    final pr = isLast
        ? pts[i].pressure
        : (pts[i].pressure + pts[i - 1].pressure) / 2;
    paint.strokeWidth = base * pressureScale(pr);
    final path = Path()..moveTo(from.dx, from.dy);
    if (isLast) {
      path.lineTo(to.dx, to.dy);
    } else {
      path.quadraticBezierTo(px[i].dx, px[i].dy, to.dx, to.dy);
    }
    canvas.drawPath(path, paint);
    from = to;
  }
}

/// Curve through [pts] using midpoint quadratic interpolation.
Path smoothPath(List<Offset> pts) {
  final path = Path()..moveTo(pts[0].dx, pts[0].dy);
  if (pts.length == 2) {
    path.lineTo(pts[1].dx, pts[1].dy);
    return path;
  }
  for (var i = 1; i < pts.length - 1; i++) {
    final mid = (pts[i] + pts[i + 1]) / 2;
    path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
  }
  path.lineTo(pts.last.dx, pts.last.dy);
  return path;
}

/// Paints the committed (finished) strokes of a page. [working] lets an
/// interactive edit (erasing, moving a selection) show its working copy
/// without touching provider state until the gesture ends.
class CommittedStrokesPainter extends CustomPainter {
  CommittedStrokesPainter({
    required this.strokes,
    required this.working,
    required this.visible,
  }) : super(repaint: working);

  final List<Stroke> strokes;
  final ValueListenable<List<Stroke>?> working;
  final bool visible;

  @override
  void paint(Canvas canvas, Size size) {
    if (!visible) return;
    for (final s in working.value ?? strokes) {
      paintStroke(canvas, size, s);
    }
  }

  @override
  bool shouldRepaint(CommittedStrokesPainter old) =>
      old.strokes != strokes ||
      old.visible != visible ||
      old.working != working;
}

/// Mutable state of the transient overlay (in-progress stroke, lasso path,
/// selection box, eraser ring). Painting is driven by listening, so pointer
/// moves never rebuild widgets.
/// A temporary mark (تحديد حر) and its current opacity (1 → 0 while fading).
class TempMark {
  TempMark(this.stroke);
  final Stroke stroke;
  double opacity = 1;
}

class OverlayModel extends ChangeNotifier {
  Stroke? live;

  /// Temporary marks on this page; they fade out and are removed. Never
  /// persisted, never part of undo history.
  final List<TempMark> marks = [];
  List<Offset> lasso = const []; // page space
  Rect? selection; // page space
  Offset? eraserCenter; // page space
  double eraserRadius = 0; // page widths
  Color? eraserColor;

  void changed() => notifyListeners();
}

class OverlayPainter extends CustomPainter {
  OverlayPainter({
    required this.model,
    required this.accent,
    required this.zoom,
  }) : super(repaint: model);

  final OverlayModel model;
  final Color accent;

  /// Current viewer zoom, used to keep selection chrome a constant on-screen
  /// size.
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    for (final m in model.marks) {
      if (m.opacity >= 1) {
        paintStroke(canvas, size, m.stroke);
      } else if (m.opacity > 0) {
        // Fade the stroke as a whole so overlapping segments don't darken.
        canvas.saveLayer(
          Offset.zero & size,
          Paint()..color = Color.fromRGBO(0, 0, 0, m.opacity),
        );
        paintStroke(canvas, size, m.stroke);
        canvas.restore();
      }
    }

    final live = model.live;
    if (live != null) paintStroke(canvas, size, live);

    if (model.lasso.length > 1) {
      final pts = [
        for (final p in model.lasso)
          Offset(p.dx * size.width, p.dy * size.height),
      ];
      final path = Path()..addPolygon(pts, false);
      canvas.drawPath(
        path,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / zoom,
      );
    }

    final sel = model.selection;
    if (sel != null) {
      final r = Rect.fromLTRB(
        sel.left * size.width,
        sel.top * size.height,
        sel.right * size.width,
        sel.bottom * size.height,
      ).inflate(6 / zoom);
      canvas.drawRect(r, Paint()..color = accent.withValues(alpha: 0.08));
      canvas.drawRect(
        r,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / zoom,
      );
      for (final c in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
        canvas.drawCircle(
          c,
          7 / zoom,
          Paint()..color = const Color(0xFFFFFFFF),
        );
        canvas.drawCircle(
          c,
          7 / zoom,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 / zoom,
        );
      }
    }

    final ec = model.eraserCenter;
    if (ec != null) {
      canvas.drawCircle(
        Offset(ec.dx * size.width, ec.dy * size.height),
        model.eraserRadius * size.width,
        Paint()
          ..color = (model.eraserColor ?? accent).withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 / zoom,
      );
    }
  }

  @override
  bool shouldRepaint(OverlayPainter old) =>
      old.model != model || old.accent != accent || old.zoom != zoom;
}
