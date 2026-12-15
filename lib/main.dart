import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme/app_theme.dart';
import 'features/annotation/data/annotation_providers.dart';
import 'features/friends/data/friends_providers.dart';
import 'features/friends/domain/friend_summary.dart';
import 'features/friends/presentation/friends_format.dart';
import 'features/friends/presentation/friends_screen.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/notifications/data/push_registrar.dart';
import 'features/notifications/data/reminder_scheduler.dart';
import 'features/settings/data/app_settings.dart';
import 'features/sync/data/position_sync.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Only the visible page and its neighbours are decoded; cap the cache so
  // browsing hundreds of pages never accumulates decoded bitmaps.
  PaintingBinding.instance.imageCache
    ..maximumSize = 8
    ..maximumSizeBytes = 160 << 20;
  await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } on Object catch (e) {
    // The app works fully offline and without an account; only syncing and
    // reading friends need Firebase.
    debugPrint('Firebase unavailable: $e');
  }
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: const QuranPenApp(),
    ),
  );
}

class QuranPenApp extends ConsumerStatefulWidget {
  const QuranPenApp({super.key, this.home});

  /// Overridable for tests.
  final Widget? home;

  @override
  ConsumerState<QuranPenApp> createState() => _QuranPenAppState();
}

class _QuranPenAppState extends ConsumerState<QuranPenApp> {
  late final AppLifecycleListener _lifecycle;
  final _pushes = <StreamSubscription<Object?>>[];
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _navigator = GlobalKey<NavigatorState>();

  /// Nudges already announced this session (each sending once).
  final _announced = <String>{};

  @override
  void initState() {
    super.initState();
    // Make sure no finished stroke is lost if Android kills the app while
    // it is in the background.
    void flush() => ref.read(annotationWriteBehindProvider).flush();
    // Leaving the app also sends the reading summary friends see, rather
    // than waiting for the debounce.
    void leave() {
      flush();
      ref.read(friendsPublisherProvider).flush();
      ref.read(positionSyncProvider).flush();
      ref.read(reminderSchedulerProvider).flush();
    }

    // Keeps the summary friends see up to date while the app runs.
    // Listened to, not just read: Riverpod pauses a provider nobody
    // listens to, and the changes it follows with it.
    ref.listenManual(friendsPublisherProvider, (_, _) {});
    // Keeps the last read page in step across the account's devices.
    ref.listenManual(positionSyncProvider, (_, _) {});
    // Daily reminders on the phone, and this device's address for friend
    // pushes. Both do nothing until the reader turns them on.
    ref.listenManual(reminderSchedulerProvider, (_, _) {});
    ref.listenManual(pushRegistrarProvider, (_, _) {});
    _followPushes();
    ref.listenManual(
      nudgesProvider,
      (_, next) => _announceNudges(next.value ?? const []),
    );
    _lifecycle = AppLifecycleListener(
      onInactive: flush,
      onHide: leave,
      onPause: flush,
      onDetach: flush,
      // The day, the time zone or the clock may have changed meanwhile.
      onResume: () {
        ref.read(reminderSchedulerProvider).schedule();
        ref.read(pushRegistrarProvider).sync();
      },
    );
  }

  /// Friend pushes: tapping one opens Friends. With the app on screen Android
  /// shows nothing, so say it here (nudges already are, above).
  Future<void> _followPushes() async {
    try {
      final messaging = ref.read(pushMessagingProvider);
      _pushes.add(messaging.opened.listen((_) => _openFriends()));
      _pushes.add(
        messaging.foreground.listen((m) {
          if (m.type != 'finished' || m.title.isEmpty) return;
          _messenger.currentState?.showSnackBar(
            SnackBar(
              content: Text(m.title),
              duration: const Duration(seconds: 6),
              persist: false,
              action: SnackBarAction(label: 'عرض', onPressed: _openFriends),
            ),
          );
        }),
      );
      if (await messaging.openedTheApp() && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openFriends());
      }
    } on Object catch (e) {
      debugPrint('Pushes unavailable: $e');
    }
  }

  void _openFriends() => _navigator.currentState?.push(
    MaterialPageRoute<void>(builder: (_) => const FriendsScreen()),
  );

  /// A friend's nudge arrived (or was waiting when the app opened).
  void _announceNudges(List<Nudge> nudges) {
    final messenger = _messenger.currentState;
    if (messenger == null) {
      // Arrived before the first frame: announce once the app is shown,
      // rather than marking it announced and losing it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _announceNudges(nudges);
      });
      return;
    }
    final fresh = [
      for (final n in nudges)
        if (!n.seen && n.sentAt != null && _announced.add(n.key)) n,
    ];
    if (fresh.isEmpty) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          fresh.length == 1
              ? nudgeMessage(fresh.single)
              : messagesFromFriendsText(fresh.length),
        ),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'عرض',
          onPressed: _openFriends,
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final s in _pushes) {
      s.cancel();
    }
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    return MaterialApp(
      title: 'Quran Pen',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      navigatorKey: _navigator,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: widget.home ?? const HomeScreen(),
    );
  }
}
