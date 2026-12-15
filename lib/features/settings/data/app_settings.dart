import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../annotation/domain/eraser.dart';

/// [text] enlarges the page so the margins and frame fall off screen.
enum PageFitMode { page, width, text }

/// How the reader animates between pages.
/// * [stack]: the turning page slides over the page beneath it, which stays
///   in place and dims slightly, like turning a leaf of a book.
/// * [slide]: both pages move together (classic carousel).
enum PageTransitionStyle { stack, slide }

enum GoalUnit { pages, juz }

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.penColor = 0xFF1B1B1B,
    this.penSize = 3,
    this.highlighterColor = 0xFFFFD54F,
    this.highlighterSize = 28,
    this.eraserSize = 20,
    this.eraserMode = EraserMode.partial,
    this.lastReadPage = 1,
    this.allowFingerDrawing = true,
    this.pressureSensitive = true,
    this.fitMode = PageFitMode.page,
    this.annotationsVisible = true,
    this.showReadingProgress = true,
    this.pageTransition = PageTransitionStyle.stack,
    this.goalUnit = GoalUnit.pages,
    this.goalAmount = 5,
    this.minPageSeconds = 20,
    this.markerColor = 0xFFC62828,
    this.markerSize = 4,
    this.markerSeconds = 5,
  });

  final ThemeMode themeMode;
  final int penColor;

  /// Pen / highlighter / eraser sizes are in thousandths of the page width.
  final double penSize;
  final int highlighterColor;
  final double highlighterSize;
  final double eraserSize;
  final EraserMode eraserMode;
  final int lastReadPage;
  final bool allowFingerDrawing;
  final bool pressureSensitive;
  final PageFitMode fitMode;
  final bool annotationsVisible;
  final bool showReadingProgress;
  final PageTransitionStyle pageTransition;

  /// Daily reading goal: [goalAmount] pages or Juz' per day.
  final GoalUnit goalUnit;
  final int goalAmount;

  /// Active seconds a page must stay visible before it counts as read.
  final int minPageSeconds;

  /// The temporary marker (تحديد حر): ink that fades away by itself, like the
  /// self-erasing pen in Samsung Notes. Never saved.
  final int markerColor;

  /// Thickness in thousandths of the page width.
  final double markerSize;

  /// Seconds the mark stays before fading out.
  final int markerSeconds;

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? penColor,
    double? penSize,
    int? highlighterColor,
    double? highlighterSize,
    double? eraserSize,
    EraserMode? eraserMode,
    int? lastReadPage,
    bool? allowFingerDrawing,
    bool? pressureSensitive,
    PageFitMode? fitMode,
    bool? annotationsVisible,
    bool? showReadingProgress,
    PageTransitionStyle? pageTransition,
    GoalUnit? goalUnit,
    int? goalAmount,
    int? minPageSeconds,
    int? markerColor,
    double? markerSize,
    int? markerSeconds,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    penColor: penColor ?? this.penColor,
    penSize: penSize ?? this.penSize,
    highlighterColor: highlighterColor ?? this.highlighterColor,
    highlighterSize: highlighterSize ?? this.highlighterSize,
    eraserSize: eraserSize ?? this.eraserSize,
    eraserMode: eraserMode ?? this.eraserMode,
    lastReadPage: lastReadPage ?? this.lastReadPage,
    allowFingerDrawing: allowFingerDrawing ?? this.allowFingerDrawing,
    pressureSensitive: pressureSensitive ?? this.pressureSensitive,
    fitMode: fitMode ?? this.fitMode,
    annotationsVisible: annotationsVisible ?? this.annotationsVisible,
    showReadingProgress: showReadingProgress ?? this.showReadingProgress,
    pageTransition: pageTransition ?? this.pageTransition,
    goalUnit: goalUnit ?? this.goalUnit,
    goalAmount: goalAmount ?? this.goalAmount,
    minPageSeconds: minPageSeconds ?? this.minPageSeconds,
    markerColor: markerColor ?? this.markerColor,
    markerSize: markerSize ?? this.markerSize,
    markerSeconds: markerSeconds ?? this.markerSeconds,
  );
}

final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Override sharedPrefsProvider in main()'),
);

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// Tablets (shortest side >= 600 dp) default to pen-only writing so a resting
/// palm or finger never leaves marks; phones default to finger drawing since
/// they have no pen. Either can be changed in Settings.
bool _looksLikeTablet() {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (views.isEmpty) return false;
  final v = views.first;
  return v.physicalSize.shortestSide / v.devicePixelRatio >= 600;
}

class SettingsNotifier extends Notifier<AppSettings> {
  late final SharedPreferences _prefs;

  @override
  AppSettings build() {
    _prefs = ref.read(sharedPrefsProvider);
    const d = AppSettings();
    return AppSettings(
      themeMode: _enumAt(ThemeMode.values, 'themeMode') ?? d.themeMode,
      penColor: _prefs.getInt('penColor') ?? d.penColor,
      penSize: _prefs.getDouble('penSize') ?? d.penSize,
      highlighterColor: _prefs.getInt('hlColor') ?? d.highlighterColor,
      highlighterSize: _prefs.getDouble('hlSize') ?? d.highlighterSize,
      eraserSize: _prefs.getDouble('eraserSize') ?? d.eraserSize,
      eraserMode: _enumAt(EraserMode.values, 'eraserMode') ?? d.eraserMode,
      lastReadPage: _prefs.getInt('lastReadPage') ?? d.lastReadPage,
      allowFingerDrawing:
          _prefs.getBool('fingerDrawing') ?? !_looksLikeTablet(),
      pressureSensitive: _prefs.getBool('pressure') ?? d.pressureSensitive,
      // A new key, so that phones which stored the old default still get
      // the text view.
      fitMode:
          _enumAt(PageFitMode.values, 'pageView') ??
          (_looksLikeTablet()
              ? _enumAt(PageFitMode.values, 'fitMode') ?? d.fitMode
              : PageFitMode.text),
      annotationsVisible: _prefs.getBool('annVisible') ?? d.annotationsVisible,
      showReadingProgress: _prefs.getBool('progress') ?? d.showReadingProgress,
      pageTransition:
          _enumAt(PageTransitionStyle.values, 'pageTransition') ??
          d.pageTransition,
      goalUnit: _enumAt(GoalUnit.values, 'goalUnit') ?? d.goalUnit,
      goalAmount: _prefs.getInt('goalAmount') ?? d.goalAmount,
      minPageSeconds: _prefs.getInt('minPageSeconds') ?? d.minPageSeconds,
      markerColor: _prefs.getInt('markerColor') ?? d.markerColor,
      markerSize: _prefs.getDouble('markerSize') ?? d.markerSize,
      markerSeconds: _prefs.getInt('markerSeconds') ?? d.markerSeconds,
    );
  }

  T? _enumAt<T>(List<T> values, String key) {
    final i = _prefs.getInt(key);
    return i != null && i >= 0 && i < values.length ? values[i] : null;
  }

  void update(AppSettings next) {
    final p = _prefs;
    p.setInt('themeMode', next.themeMode.index);
    p.setInt('penColor', next.penColor);
    p.setDouble('penSize', next.penSize);
    p.setInt('hlColor', next.highlighterColor);
    p.setDouble('hlSize', next.highlighterSize);
    p.setDouble('eraserSize', next.eraserSize);
    p.setInt('eraserMode', next.eraserMode.index);
    p.setInt('lastReadPage', next.lastReadPage);
    p.setBool('fingerDrawing', next.allowFingerDrawing);
    p.setBool('pressure', next.pressureSensitive);
    p.setInt('pageView', next.fitMode.index);
    p.setBool('annVisible', next.annotationsVisible);
    p.setBool('progress', next.showReadingProgress);
    p.setInt('pageTransition', next.pageTransition.index);
    p.setInt('goalUnit', next.goalUnit.index);
    p.setInt('goalAmount', next.goalAmount);
    p.setInt('minPageSeconds', next.minPageSeconds);
    p.setInt('markerColor', next.markerColor);
    p.setDouble('markerSize', next.markerSize);
    p.setInt('markerSeconds', next.markerSeconds);
    state = next;
  }

  /// When [AppSettings.lastReadPage] was reached; null for a page saved
  /// before times were recorded. Used to sync between devices.
  DateTime? get lastReadAt {
    final ms = _prefs.getInt('lastReadAt');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Called on every page turn, so it writes just the two keys.
  void setLastReadPage(int page) {
    if (state.lastReadPage == page) return;
    // Always later than the position it replaces, even if that came from a
    // device whose clock is ahead of this one.
    var at = DateTime.now().millisecondsSinceEpoch;
    final previous = _prefs.getInt('lastReadAt');
    if (previous != null && at <= previous) at = previous + 1;
    _savePosition(page, at);
  }

  /// A position and its time as synced from the account.
  void setSyncedPosition(int page, DateTime at) =>
      _savePosition(page, at.millisecondsSinceEpoch);

  void _savePosition(int page, int atMs) {
    // The time first: whoever reacts to the new page reads it.
    _prefs.setInt('lastReadAt', atMs);
    _prefs.setInt('lastReadPage', page);
    if (state.lastReadPage != page) {
      state = state.copyWith(lastReadPage: page);
    }
  }
}
