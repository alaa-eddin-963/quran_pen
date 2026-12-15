import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_metadata.dart';
import '../../../core/utilities/page_transform.dart';
import '../../annotation/data/annotation_providers.dart';
import '../../annotation/data/annotation_repository.dart';
import '../../annotation/input/pointer_policy.dart';
import '../../annotation/input/pointer_policy_provider.dart';
import '../../annotation/presentation/annotation_layer.dart';
import '../../annotation/presentation/annotation_toolbar.dart';
import '../../annotation/presentation/tool_state.dart';
import '../../bookmarks/data/bookmark_providers.dart';
import '../../reading_progress/data/reading_providers.dart';
import '../../reading_progress/domain/reading_tracker.dart';
import '../../reading_progress/presentation/widgets/goal_reached_pill.dart';
import '../../settings/data/app_settings.dart';
import '../../settings/presentation/settings_screen.dart';
import '../data/mushaf_assets.dart';
import 'mushaf_page.dart';
import 'quran_index.dart';
import 'zoomable_page.dart';

class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.initialPage});
  final int initialPage;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen>
    implements PageSwipeHandler {
  late final PageController _pages;

  /// Current page. A notifier rather than state so that turning a page only
  /// rebuilds the bars, never the PageView mid-animation.
  late final _current = ValueNotifier<int>(clampPage(widget.initialPage));
  int get _page => _current.value;

  /// The page this reader last came to rest on. Only a real change is saved,
  /// so a touch that snaps back cannot overwrite a newer page synced from
  /// another device.
  late int _settledPage;
  Drag? _swipe;
  final _zoomControllers = <int, ZoomablePageController>{};
  bool _chrome = true;
  bool _toolbar = true;
  bool _fullscreen = false;
  late final AnnotationWriteBehind _writeBehind;
  late final ReadingTracker _tracker;
  bool _goalToast = false;

  @override
  void initState() {
    super.initState();
    _settledPage = _page;
    _pages = PageController(initialPage: _page - 1);
    _writeBehind = ref.read(annotationWriteBehindProvider);
    _tracker = ref.read(readingTrackerProvider)..open(_page);
    // On a phone the text view fills the screen, so start without the bars.
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    if (ref.read(settingsProvider).fitMode == PageFitMode.text &&
        view.physicalSize.shortestSide / view.devicePixelRatio < 600) {
      _chrome = _toolbar = false;
    }
  }

  @override
  void dispose() {
    _tracker.close();
    _pages.dispose();
    _current.dispose();
    _writeBehind.flush();
    if (_fullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  /// Fires as soon as a swipe crosses the half-way point, i.e. while the
  /// page is still animating: keep this cheap.
  void _onPageChanged(int index) {
    final page = index + 1;
    _current.value = page;
    _tracker.setPage(page);
    ref.read(lassoSelectionProvider.notifier).clear();
    _precacheAround(page);
  }

  /// Runs once the page has come to rest; storage work happens here so it
  /// never competes with the turning animation.
  bool _onScrollEnd(ScrollEndNotification n) {
    final page = _page;
    if (page != _settledPage) {
      _settledPage = page;
      ref.read(settingsProvider.notifier).setLastReadPage(page);
    }
    _writeBehind.flush();
    // Pages more than one away have been disposed by the PageView.
    _zoomControllers.removeWhere((p, _) => (p - page).abs() > 1);
    return false;
  }

  /// Another device read further on while this reader was open: offer to go
  /// there rather than turning the page under the reader.
  void _offerSyncedPage(int page) {
    if (page == _settledPage || page == _page) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('وصلت على جهاز آخر إلى صفحة $page'),
          duration: const Duration(seconds: 8),
          persist: false,
          action: SnackBarAction(
            label: 'انتقال',
            onPressed: () {
              if (mounted) _goTo(page);
            },
          ),
        ),
      );
  }

  /// Decodes the neighbouring pages ahead of time so a turn never shows a
  /// blank page while a 1700 px image is being decoded. The image cache keeps
  /// at most 8 entries, so this holds about five pages in memory.
  void _precacheAround(int page) {
    final assets = ref.read(mushafAssetsProvider).value;
    if (assets == null || !mounted) return;
    for (final p in [page + 1, page - 1, page + 2, page - 2]) {
      if (p < 1 || p > kPageCount) continue;
      final path = assets.pathFor(p);
      if (path != null) precacheImage(AssetImage(path), context);
    }
  }

  /// Book-like turn: the page with the lower index stays where it is and
  /// dims while the next page slides over it with a soft shadow. PageView
  /// paints higher indices on top, which is what makes this work.
  Widget _pageTransition(int index, double width, Widget child) {
    final bg = Theme.of(context).colorScheme.surfaceContainerLowest;
    return AnimatedBuilder(
      animation: _pages,
      child: child,
      builder: (context, child) {
        final pos = _pages.hasClients && _pages.position.haveDimensions
            ? _pages.page!
            : (_page - 1).toDouble();
        final t = pos - index; // (0,1): page is underneath; (-1,0): on top
        final under = t > 0 && t < 1 ? t : 0.0;
        final onTop = t < 0 && t > -1;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        // The widget structure must be identical in every state: a change of
        // wrapper type would remount the page mid-swipe and drop the finger.
        return Transform.translate(
          // Cancel the scroll offset so the lower page stays in place.
          offset: Offset((rtl ? -1 : 1) * under * width, 0),
          child: Transform.scale(
            scale: 1 - 0.03 * under,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: bg,
                boxShadow: onTop
                    ? const [
                        BoxShadow(
                          color: Color(0x40000000),
                          blurRadius: 28,
                          spreadRadius: 2,
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.22 * under),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // PageSwipeHandler: drive the PageView like its own drag recogniser would.
  // ScrollDragController handles the RTL axis reversal for us.

  @override
  void swipeStart(Offset globalPosition) {
    _swipe?.cancel();
    _swipe = _pages.position.drag(
      DragStartDetails(globalPosition: globalPosition),
      () => _swipe = null,
    );
  }

  @override
  void swipeUpdate(double dx, Offset globalPosition) => _swipe?.update(
    DragUpdateDetails(
      globalPosition: globalPosition,
      delta: Offset(dx, 0),
      primaryDelta: dx,
    ),
  );

  @override
  void swipeEnd(double velocityX) {
    _swipe?.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(velocityX, 0)),
        primaryVelocity: velocityX,
      ),
    );
    _swipe = null;
  }

  void _goTo(int? page) {
    if (page == null) return;
    _pages.jumpToPage(clampPage(page) - 1);
  }

  void _step(int delta) {
    final target = clampPage(_page + delta);
    if (target == _page) return;
    _pages.animateToPage(
      target - 1,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  /// Settings covers the reader: no reading time or page counts meanwhile.
  Future<void> _openSettings() async {
    _tracker.setCovered(true);
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    _tracker.setCovered(false);
  }

  void _toggleFullscreen() {
    setState(() {
      _fullscreen = !_fullscreen;
      _chrome = !_fullscreen;
    });
    SystemChrome.setEnabledSystemUIMode(
      _fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final policy = ref.watch(pointerPolicyProvider);
    final tool = ref.watch(toolProvider).tool;
    final scheme = Theme.of(context).colorScheme;
    final fingerDraws = settings.allowFingerDrawing && tool != Tool.none;
    final stacked = settings.pageTransition == PageTransitionStyle.stack;
    ref.listen(mushafAssetsProvider, (_, _) => _precacheAround(_page));
    ref.listen(
      settingsProvider.select((s) => s.lastReadPage),
      (_, page) => _offerSyncedPage(page),
    );
    ref.listen(goalReachedProvider, (_, _) async {
      setState(() => _goalToast = true);
      await Future<void>.delayed(const Duration(seconds: 5));
      if (mounted) setState(() => _goalToast = false);
    });

    final reader = LayoutBuilder(
      builder: (context, constraints) =>
          NotificationListener<ScrollEndNotification>(
            onNotification: _onScrollEnd,
            child: _pageView(
              settings,
              policy,
              fingerDraws,
              stacked ? constraints.maxWidth : null,
            ),
          ),
    );

    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Stack(
        children: [
          Positioned.fill(
            // Keep the enlarged text clear of the notch and system bars.
            child: settings.fitMode == PageFitMode.text
                ? SafeArea(child: reader)
                : reader,
          ),
          // Quiet acknowledgement of today's goal; never takes input.
          Positioned(
            top: 76,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _goalToast ? 1 : 0,
                duration: const Duration(milliseconds: 600),
                child: const Center(child: GoalReachedPill()),
              ),
            ),
          ),
          _Chrome(
            visible: _chrome,
            top: true,
            child: ValueListenableBuilder<int>(
              valueListenable: _current,
              builder: (context, page, _) => _TopBar(
                page: page,
                fullscreen: _fullscreen,
                onIndex: () async =>
                    _goTo(await showQuranIndexSheet(context, page)),
                onGoTo: () async =>
                    _goTo(await showGoToPageDialog(context, page)),
                onFit: () => _zoomControllers[page]?.fit(),
                onFullscreen: _toggleFullscreen,
                onPrev: () => _step(-1),
                onNext: () => _step(1),
                onSettings: _openSettings,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: ValueListenableBuilder<int>(
                valueListenable: _current,
                builder: (context, page, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_toolbar)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnnotationToolbar(
                            page: page,
                            onHide: () => setState(() => _toolbar = false),
                          ),
                        ),
                      )
                    else if (_chrome)
                      Align(
                        alignment: AlignmentDirectional.bottomStart,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: FloatingActionButton.small(
                            heroTag: 'tools',
                            tooltip: 'إظهار الأدوات',
                            onPressed: () => setState(() => _toolbar = true),
                            child: const Icon(Icons.draw_outlined),
                          ),
                        ),
                      ),
                    if (settings.showReadingProgress && _chrome)
                      LinearProgressIndicator(
                        value: page / kPageCount,
                        minHeight: 3,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// [stackWidth] is the viewport width when the stacked transition is on,
  /// null for the plain slide.
  Widget _pageView(
    AppSettings settings,
    PointerPolicy policy,
    bool fingerDraws,
    double? stackWidth,
  ) {
    return PageView.builder(
      controller: _pages,
      itemCount: kPageCount,
      allowImplicitScrolling: true, // keeps the neighbour pages laid out
      // The PageView never reads pointers itself: ZoomablePage decides what a
      // finger means and forwards swipes via PageSwipeHandler. Snapping and
      // fling still come from the PageView's page physics.
      physics: const NeverScrollableScrollPhysics(),
      onPageChanged: _onPageChanged,
      itemBuilder: (context, index) {
        final page = index + 1;
        final content = RepaintBoundary(
          child: ZoomablePage(
            key: ValueKey(page),
            policy: policy,
            fitMode: settings.fitMode,
            textArea: textAreaForPage(page),
            fingerDraws: fingerDraws,
            swipeHandler: this,
            controller: _zoomControllers.putIfAbsent(
              page,
              ZoomablePageController.new,
            ),
            onTap: () => setState(() => _chrome = !_chrome),
            builder: (context, zoom) => Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(child: MushafPage(page: page)),
                AnnotationLayer(page: page, zoom: zoom),
              ],
            ),
          ),
        );
        return stackWidth == null
            ? content
            : _pageTransition(index, stackWidth, content);
      },
    );
  }
}

class _Chrome extends StatelessWidget {
  const _Chrome({
    required this.visible,
    required this.top,
    required this.child,
  });
  final bool visible;
  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: top ? 0 : null,
    bottom: top ? null : 0,
    child: IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : Offset(0, top ? -1 : 1),
        duration: const Duration(milliseconds: 200),
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: child,
        ),
      ),
    ),
  );
}

class _TopBar extends ConsumerWidget {
  const _TopBar({
    required this.page,
    required this.fullscreen,
    required this.onIndex,
    required this.onGoTo,
    required this.onFit,
    required this.onFullscreen,
    required this.onPrev,
    required this.onNext,
    required this.onSettings,
  });

  final int page;
  final bool fullscreen;
  final VoidCallback onIndex, onGoTo, onFit, onFullscreen, onPrev, onNext;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final bookmarked = ref.watch(isBookmarkedProvider(page));
    final surah = surahForPage(page);
    final compact = MediaQuery.sizeOf(context).width < 720;
    return Material(
      color: scheme.surface.withValues(alpha: 0.96),
      elevation: 2,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              const BackButton(),
              const SizedBox(width: 4),
              Expanded(
                child: InkWell(
                  onTap: onIndex,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'سورة ${surah.nameAr}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          'الجزء ${juzForPage(page).number}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'الصفحة السابقة',
                onPressed: page > 1 ? onPrev : null,
                icon: const Icon(Icons.chevron_right),
              ),
              ActionChip(
                label: Text('$page / $kPageCount'),
                onPressed: onGoTo,
                tooltip: 'الانتقال إلى صفحة',
              ),
              IconButton(
                tooltip: 'الصفحة التالية',
                onPressed: page < kPageCount ? onNext : null,
                icon: const Icon(Icons.chevron_left),
              ),
              const SizedBox(width: 8),
              if (compact)
                PopupMenuButton<String>(
                  tooltip: 'المزيد',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (v) {
                    switch (v) {
                      case 'index':
                        onIndex();
                      case 'bookmark':
                        toggleBookmark(ref, page);
                      case 'fit':
                        onFit();
                      case 'full':
                        onFullscreen();
                      case 'settings':
                        onSettings();
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'index',
                      child: Text('السور والأجزاء'),
                    ),
                    PopupMenuItem(
                      value: 'bookmark',
                      child: Text(bookmarked ? 'إزالة العلامة' : 'إضافة علامة'),
                    ),
                    const PopupMenuItem(
                      value: 'fit',
                      child: Text('ملاءمة الصفحة'),
                    ),
                    PopupMenuItem(
                      value: 'full',
                      child: Text(
                        fullscreen ? 'إنهاء ملء الشاشة' : 'ملء الشاشة',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'settings',
                      child: Text('الإعدادات'),
                    ),
                  ],
                )
              else ...[
                IconButton(
                  tooltip: 'السور والأجزاء',
                  onPressed: onIndex,
                  icon: const Icon(Icons.menu_book_outlined),
                ),
                IconButton(
                  tooltip: bookmarked ? 'إزالة العلامة' : 'إضافة علامة',
                  onPressed: () => toggleBookmark(ref, page),
                  icon: Icon(
                    bookmarked ? Icons.bookmark : Icons.bookmark_border,
                    color: bookmarked ? const Color(0xFFC5A253) : null,
                  ),
                ),
                IconButton(
                  tooltip: 'ملاءمة الصفحة',
                  onPressed: onFit,
                  icon: const Icon(Icons.fit_screen_outlined),
                ),
                IconButton(
                  tooltip: fullscreen ? 'إنهاء ملء الشاشة' : 'ملء الشاشة',
                  onPressed: onFullscreen,
                  icon: Icon(
                    fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                  ),
                ),
                IconButton(
                  tooltip: 'الإعدادات',
                  onPressed: onSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
