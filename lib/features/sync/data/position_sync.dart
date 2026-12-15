import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_metadata.dart';
import '../../account/data/account_service.dart';
import '../../settings/data/app_settings.dart';

/// Where the reader was, and when they got there.
class ReadingPosition {
  const ReadingPosition(this.page, this.readAt);
  final int page;
  final DateTime readAt;
}

abstract interface class PositionStore {
  /// The account's saved position, live; null when there is none.
  Stream<ReadingPosition?> watch(String uid);
  Future<void> save(String uid, ReadingPosition p);
  Future<void> delete(String uid);
}

/// Firestore `progress/{uid}`: {page, readAt}, owner only. The rules refuse
/// a write that is not newer than the stored one, so a device that was
/// offline cannot put an old page back.
class FirestorePositionStore implements PositionStore {
  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      FirebaseFirestore.instance.doc('progress/$uid');

  @override
  Stream<ReadingPosition?> watch(String uid) => _doc(uid)
      .snapshots()
      // Offline with nothing cached says nothing about what the server has.
      .where((s) => s.exists || !s.metadata.isFromCache)
      .map((s) {
        final page = s.data()?['page'];
        final readAt = s.data()?['readAt'];
        if (page is! int || readAt is! Timestamp) return null;
        return ReadingPosition(clampPage(page), readAt.toDate());
      });

  @override
  Future<void> save(String uid, ReadingPosition p) =>
      _doc(uid).set({'page': p.page, 'readAt': Timestamp.fromDate(p.readAt)});

  @override
  Future<void> delete(String uid) => _doc(uid).delete();
}

final positionStoreProvider = Provider<PositionStore>(
  (ref) => FirestorePositionStore(),
);

/// Keeps the last read page the same on every device signed in to the
/// account: whichever position is newest wins (not the highest page).
///
/// Must be *listened to* (main uses `ref.listenManual`), like the friends
/// publisher.
final positionSyncProvider = Provider<PositionSync>((ref) {
  final sync = PositionSync(ref);
  ref.listen(
    accountProvider,
    (_, next) => sync.follow(next.value?.uid),
    fireImmediately: true,
  );
  ref.listen(
    settingsProvider.select((s) => s.lastReadPage),
    (_, _) => sync.schedule(),
  );
  ref.onDispose(sync.dispose);
  return sync;
});

class PositionSync {
  PositionSync(this._ref);
  final Ref _ref;

  /// A page turn is sent once the reader has stayed put this long.
  static const delay = Duration(seconds: 3);

  StreamSubscription<ReadingPosition?>? _sub;
  Timer? _timer;
  String? _uid;

  /// The stored position, as last heard from the store.
  ReadingPosition? _cloud;

  /// The stored position was deleted (the account is being deleted on
  /// another device): do not write it back.
  bool _removed = false;

  SettingsNotifier get _settings => _ref.read(settingsProvider.notifier);
  PositionStore get _store => _ref.read(positionStoreProvider);

  /// Follows the account that is signed in; null stops syncing.
  void follow(String? uid) {
    if (uid == _uid) return;
    _stop();
    _uid = uid;
    if (uid == null) return;
    try {
      _sub = _store
          .watch(uid)
          .listen(
            _receive,
            onError: (Object e) => debugPrint('Reading position not read: $e'),
          );
    } on Object catch (e) {
      debugPrint('Reading position sync unavailable: $e');
    }
  }

  void _receive(ReadingPosition? cloud) {
    if (cloud == null && _cloud != null) _removed = true;
    if (cloud != null) _removed = false;
    _cloud = cloud;
    final localAt = _settings.lastReadAt;
    if (cloud != null && (localAt == null || cloud.readAt.isAfter(localAt))) {
      _settings.setSyncedPosition(cloud.page, cloud.readAt);
      return;
    }
    // A page saved before the app recorded times: offer it as the oldest
    // possible, so any reading elsewhere wins over it.
    if (cloud == null &&
        localAt == null &&
        _ref.read(settingsProvider).lastReadPage > 1) {
      _settings.setSyncedPosition(
        _ref.read(settingsProvider).lastReadPage,
        DateTime.fromMillisecondsSinceEpoch(1),
      );
    }
    _push();
  }

  void schedule() {
    if (_uid == null) return;
    _timer?.cancel();
    _timer = Timer(delay, _push);
  }

  /// Leaving the app: send now rather than wait.
  void flush() {
    if (_timer?.isActive ?? false) _push();
  }

  /// Sends the local position if it is newer than the stored one. Offline,
  /// Firestore keeps the write and sends it later.
  Future<void> _push() async {
    _timer?.cancel();
    final uid = _uid;
    final readAt = _settings.lastReadAt;
    if (uid == null || readAt == null || _removed) return;
    final cloud = _cloud;
    if (cloud != null && !readAt.isAfter(cloud.readAt)) return;
    final page = _ref.read(settingsProvider).lastReadPage;
    try {
      await _store.save(uid, ReadingPosition(page, readAt));
    } on Object catch (e) {
      // Refused because another device got there later.
      debugPrint('Reading position not saved: $e');
    }
  }

  /// Account deletion: stops syncing, so nothing writes the position back,
  /// and deletes it. Call [resume] afterwards, whether or not the account
  /// was deleted.
  Future<void> erase(String uid) async {
    _stop();
    await _store.delete(uid);
  }

  void resume() => follow(_ref.read(accountServiceProvider).current?.uid);

  void _stop() {
    _timer?.cancel();
    _sub?.cancel();
    _sub = null;
    _uid = null;
    _cloud = null;
    _removed = false;
  }

  void dispose() => _stop();
}
