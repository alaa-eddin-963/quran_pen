import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/reading_stats.dart';
import '../progress_format.dart';

/// Pages read per day: one series, one colour, with the daily goal drawn as
/// a dashed reference line. Time runs in the reading direction (right to
/// left in RTL). Tap a bar for its exact value; the value of the selected
/// bar is shown, never a number on every bar.
class PagesBarChart extends StatefulWidget {
  const PagesBarChart({
    super.key,
    required this.days,
    required this.axisLabel,
    this.height = 220,
  });

  final List<ReportDay> days;

  /// Label under bar i, or null to leave it blank (keeps month axes calm).
  final String? Function(int index) axisLabel;
  final double height;

  @override
  State<PagesBarChart> createState() => _PagesBarChartState();
}

class _PagesBarChartState extends State<PagesBarChart> {
  int? _selected;

  @override
  void didUpdateWidget(PagesBarChart old) {
    super.didUpdateWidget(old);
    if (old.days.length != widget.days.length) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final days = widget.days;
    final selected = _selected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 22,
          child: selected == null
              ? null
              : Text(
                  '${dayTitle(days[selected].day)}: '
                  '${pagesText(days[selected].pages)}'
                  ' • الهدف ${days[selected].goalPages}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
        ),
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, c) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                final i = _indexAt(d.localPosition.dx, c.maxWidth, rtl);
                setState(() => _selected = i == _selected ? null : i);
              },
              child: Semantics(
                label: 'مخطط الصفحات المقروءة يومياً',
                child: CustomPaint(
                  size: Size(c.maxWidth, widget.height),
                  painter: _BarsPainter(
                    days: days,
                    rtl: rtl,
                    selected: selected,
                    bar: ProgressColors.of(context).complete,
                    grid: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.5,
                    ),
                    goal: theme.colorScheme.onSurfaceVariant,
                    surface: theme.colorScheme.surfaceContainerLow,
                    labelStyle: theme.textTheme.labelSmall!.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    axisLabel: widget.axisLabel,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  int? _indexAt(double x, double width, bool rtl) {
    final n = widget.days.length;
    if (n == 0) return null;
    final slot = width / n;
    var i = (x / slot).floor().clamp(0, n - 1);
    if (rtl) i = n - 1 - i;
    return i;
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.days,
    required this.rtl,
    required this.selected,
    required this.bar,
    required this.grid,
    required this.goal,
    required this.surface,
    required this.labelStyle,
    required this.axisLabel,
  });

  final List<ReportDay> days;
  final bool rtl;
  final int? selected;
  final Color bar, grid, goal, surface;
  final TextStyle labelStyle;
  final String? Function(int) axisLabel;

  static const _axisH = 22.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty) return;
    final n = days.length;
    final plotH = size.height - _axisH;
    final goalPages = days.last.goalPages;
    final maxV = math.max(
      1,
      math.max(goalPages, days.map((d) => d.pages).fold(0, math.max)),
    );
    final top = maxV * 1.15;
    double y(num v) => plotH - plotH * v / top;
    final slot = size.width / n;
    double slotLeft(int i) => (rtl ? n - 1 - i : i) * slot;

    // Recessive baseline.
    canvas.drawLine(
      Offset(0, plotH),
      Offset(size.width, plotH),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );

    // Bars: thin, rounded data end, anchored on the baseline, 2px gaps.
    final barW = math.min(28.0, math.max(3.0, slot - 2));
    for (var i = 0; i < n; i++) {
      final v = days[i].pages;
      final x = slotLeft(i) + (slot - barW) / 2;
      if (v > 0) {
        final r = RRect.fromRectAndCorners(
          Rect.fromLTRB(x, y(v), x + barW, plotH),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        canvas.drawRRect(
          r,
          Paint()
            ..color = selected == null || selected == i
                ? bar
                : bar.withValues(alpha: 0.45),
        );
      }
      final label = axisLabel(i);
      if (label != null) {
        _text(canvas, label, Offset(slotLeft(i) + slot / 2, plotH + 4));
      }
    }

    // Goal reference line (dashed) with a direct label.
    final gy = y(goalPages);
    final dash = Paint()
      ..color = goal
      ..strokeWidth = 1.2;
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(
        Offset(x, gy),
        Offset(math.min(x + 5, size.width), gy),
        dash,
      );
    }
    // Label at the line's start (right in RTL) on a surface-coloured
    // backing, so it stays legible wherever the bars are.
    final tp = TextPainter(
      text: TextSpan(text: 'الهدف $goalPages', style: labelStyle),
      textDirection: TextDirection.rtl,
    )..layout();
    final lx = rtl ? size.width - tp.width - 6 : 6.0;
    final ly = math.max(0.0, gy - tp.height - 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(lx - 4, ly - 1, tp.width + 8, tp.height + 2),
        const Radius.circular(4),
      ),
      Paint()..color = surface.withValues(alpha: 0.9),
    );
    tp.paint(canvas, Offset(lx, ly));
  }

  void _text(Canvas canvas, String s, Offset topCenter) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: labelStyle),
      textDirection: TextDirection.rtl,
    )..layout();
    tp.paint(canvas, topCenter - Offset(tp.width / 2, 0));
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.days != days ||
      old.selected != selected ||
      old.bar != bar ||
      old.rtl != rtl;
}
