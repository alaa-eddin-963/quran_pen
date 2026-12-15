import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/data/app_settings.dart';
import '../domain/eraser.dart';
import '../domain/stroke.dart';

/// [marker] is the temporary marker ("تحديد حر"): freehand ink that fades
/// away after a few seconds and is never saved. [lasso] selects ink to
/// move, resize or delete it.
enum Tool { none, pen, highlighter, eraser, marker, lasso }

const List<Color> kPenPalette = [
  Color(0xFF1B1B1B),
  Color(0xFF0B5D43),
  Color(0xFF1565C0),
  Color(0xFFC62828),
  Color(0xFF6A1B9A),
  Color(0xFFEF6C00),
  Color(0xFF00897B),
  Color(0xFF795548),
];

const List<Color> kHighlighterPalette = [
  Color(0xFFFFD54F),
  Color(0xFFA5D6A7),
  Color(0xFF81D4FA),
  Color(0xFFF48FB1),
  Color(0xFFFFAB91),
  Color(0xFFCE93D8),
  Color(0xFFE6EE9C),
  Color(0xFFB0BEC5),
];

/// Size ranges in thousandths of the page width.
const (double, double) kPenSizeRange = (1, 14);
const (double, double) kHighlighterSizeRange = (10, 80);
const (double, double) kEraserSizeRange = (8, 60);
const (double, double) kMarkerSizeRange = (1, 20);

/// Seconds a temporary mark stays before fading out.
const (int, int) kMarkerSecondsRange = (1, 30);

class ToolState {
  const ToolState({this.tool = Tool.pen});
  final Tool tool;
  ToolState copyWith({Tool? tool}) => ToolState(tool: tool ?? this.tool);
}

/// Colour, size and eraser mode live in [settingsProvider] (so they persist);
/// the active tool is session state.
final toolProvider = NotifierProvider<ToolNotifier, ToolState>(
  ToolNotifier.new,
);

class ToolNotifier extends Notifier<ToolState> {
  @override
  ToolState build() => const ToolState();

  void select(Tool t) => state = state.copyWith(tool: t);

  void setColor(int argb) {
    final s = ref.read(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    switch (state.tool) {
      case Tool.highlighter:
        n.update(s.copyWith(highlighterColor: argb));
      case Tool.marker:
        n.update(s.copyWith(markerColor: argb));
      default:
        n.update(s.copyWith(penColor: argb));
    }
  }

  void setMarkerSeconds(int seconds) {
    final s = ref.read(settingsProvider);
    ref
        .read(settingsProvider.notifier)
        .update(s.copyWith(markerSeconds: seconds));
  }

  void setSize(double v) {
    final s = ref.read(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    switch (state.tool) {
      case Tool.highlighter:
        n.update(s.copyWith(highlighterSize: v));
      case Tool.eraser:
        n.update(s.copyWith(eraserSize: v));
      case Tool.marker:
        n.update(s.copyWith(markerSize: v));
      default:
        n.update(s.copyWith(penSize: v));
    }
  }

  void setEraserMode(EraserMode m) {
    final s = ref.read(settingsProvider);
    ref.read(settingsProvider.notifier).update(s.copyWith(eraserMode: m));
  }
}

StrokeType? strokeTypeFor(Tool t) => switch (t) {
  Tool.pen => StrokeType.pen,
  Tool.highlighter => StrokeType.highlighter,
  _ => null,
};

/// Strokes currently selected with the lasso (a single page at a time).
class LassoSelection {
  const LassoSelection(this.page, this.ids);
  final int page;
  final Set<String> ids;
}

final lassoSelectionProvider =
    NotifierProvider<LassoSelectionNotifier, LassoSelection?>(
      LassoSelectionNotifier.new,
    );

class LassoSelectionNotifier extends Notifier<LassoSelection?> {
  @override
  LassoSelection? build() => null;

  void set(int page, Set<String> ids) =>
      state = ids.isEmpty ? null : LassoSelection(page, ids);
  void clear() => state = null;
}
