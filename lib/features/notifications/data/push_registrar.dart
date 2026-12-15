import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/data/account_service.dart';
import '../../settings/data/app_settings.dart';
import 'notification_prefs.dart';

/// Firebase Cloud Messaging, as far as the app uses it.
abstract interface class PushMessaging {
  /// This installation's address for pushes.
  Future<String?> token();
  Future<void> deleteToken();
  Stream<String> get tokenRefresh;

  /// The `type` of a push that arrives while the app is on screen (Android
  /// shows nothing itself then), with its title.
  Stream<({String type, String title})> get foreground;

  /// The reader tapped a push.
  Stream<void> get opened;

  /// Whether tapping a push is what started the app.
  Future<bool> openedTheApp();
}

// The token calls are deprecated in favour of installation IDs, which the
// sender (functions/index.js) does not use yet. Move both together.
// ignore_for_file: deprecated_member_use
class FirebasePushMessaging implements PushMessaging {
  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  @override
  Future<String?> token() => _fcm.getToken();
  @override
  Future<void> deleteToken() => _fcm.deleteToken();
  @override
  Stream<String> get tokenRefresh => _fcm.onTokenRefresh;
  @override
  Stream<({String type, String title})> get foreground =>
      FirebaseMessaging.onMessage.map(
        (m) => (
          type: '${m.data['type'] ?? ''}',
          title: m.notification?.title ?? '',
        ),
      );
  @override
  Stream<void> get opened => FirebaseMessaging.onMessageOpenedApp;
  @override
  Future<bool> openedTheApp() async => await _fcm.getInitialMessage() != null;
}

/// Where the push sender finds a reader's devices.
abstract interface class PushStore {
  Future<void> save(String uid, String token, Map<String, Object> data);
  Future<void> delete(String uid, String token);

  /// Every device and the sender's notes (account deletion).
  Future<void> deleteAll(String uid);
}

/// Firestore layout (see firestore.rules):
///
///     push/{uid}/devices/{token}  {finished, nudges, quietFrom, quietTo,
///                                  utcOffset, updatedAt}
///     notified/{uid}              written by the sender only
class FirestorePushStore implements PushStore {
  FirebaseFirestore get _fs => FirebaseFirestore.instance;

  @override
  Future<void> save(String uid, String token, Map<String, Object> data) => _fs
      .doc('push/$uid/devices/$token')
      .set({...data, 'updatedAt': FieldValue.serverTimestamp()});

  @override
  Future<void> delete(String uid, String token) =>
      _fs.doc('push/$uid/devices/$token').delete();

  @override
  Future<void> deleteAll(String uid) async {
    final devices = await _fs.collection('push/$uid/devices').get();
    for (final d in devices.docs) {
      await d.reference.delete();
    }
    await _fs.doc('notified/$uid').delete();
  }
}

final pushMessagingProvider = Provider<PushMessaging>(
  (ref) => FirebasePushMessaging(),
);
final pushStoreProvider = Provider<PushStore>((ref) => FirestorePushStore());

/// Registers this device for friend pushes while the reader is signed in and
/// asked for them. Must be *listened to* (main uses `ref.listenManual`).
final pushRegistrarProvider = Provider<PushRegistrar>((ref) {
  final r = PushRegistrar(ref);
  ref.listen(accountProvider, (_, _) => r.sync(), fireImmediately: true);
  ref.listen(notificationPrefsProvider, (_, _) => r.sync());
  ref.onDispose(r.dispose);
  return r;
});

class PushRegistrar {
  PushRegistrar(this._ref);
  final Ref _ref;

  static const _uidKey = 'push.uid';
  static const _tokenKey = 'push.token';

  /// Offline, a Firestore write does not complete until there is a
  /// connection; signing out must not wait for that.
  static const patience = Duration(seconds: 8);

  StreamSubscription<String>? _refresh;
  Future<void> _chain = Future.value();
  bool _suspended = false;

  PushStore get _store => _ref.read(pushStoreProvider);
  PushMessaging get _messaging => _ref.read(pushMessagingProvider);

  /// One operation at a time; a failure does not block the next.
  Future<void> _queue(Future<void> Function() body) {
    final run = _chain.then((_) => body());
    _chain = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> sync() => _queue(_sync);

  Future<void> _sync() async {
    if (_suspended) return;
    final uid = _ref.read(accountServiceProvider).current?.uid;
    final prefs = _ref.read(notificationPrefsProvider);
    final wanted = _ref.read(friendPushReadyProvider) && prefs.anyPush;
    if (uid == null || !wanted) return _remove();
    final local = _ref.read(sharedPrefsProvider);
    try {
      _refresh ??= _messaging.tokenRefresh.listen((_) => sync());
      final token = await _messaging.token();
      if (token == null) return;
      final oldUid = local.getString(_uidKey);
      final oldToken = local.getString(_tokenKey);
      if (oldUid == uid && oldToken != null && oldToken != token) {
        await _store.delete(uid, oldToken).timeout(patience);
      }
      // Remembered first, so it is removed even if the write is still queued.
      await local.setString(_uidKey, uid);
      await local.setString(_tokenKey, token);
      await _store
          .save(uid, token, {
            'finished': prefs.friendFinished,
            'nudges': prefs.nudges,
            // Equal times mean no quiet hours.
            'quietFrom': prefs.quiet ? prefs.quietFrom : 0,
            'quietTo': prefs.quiet ? prefs.quietTo : 0,
            'utcOffset': DateTime.now().timeZoneOffset.inMinutes,
          })
          .timeout(patience);
    } on Object catch (e) {
      debugPrint('Push not registered: $e');
    }
  }

  Future<void> _remove() async {
    final local = _ref.read(sharedPrefsProvider);
    final uid = local.getString(_uidKey);
    final token = local.getString(_tokenKey);
    if (uid == null || token == null) return;
    try {
      await _store.delete(uid, token).timeout(patience);
    } on Object catch (e) {
      debugPrint('Push device not removed: $e');
    }
    try {
      // Stops delivery even if the document could not be deleted.
      await _messaging.deleteToken().timeout(patience);
    } on Object catch (e) {
      debugPrint('Push token not deleted: $e');
    }
    await local.remove(_uidKey);
    await local.remove(_tokenKey);
  }

  /// Before signing out, while the rules still allow the delete. Call
  /// [resume] afterwards.
  Future<void> signOut() {
    _suspended = true;
    return _queue(_remove);
  }

  /// Account deletion. Throws if the data could not be deleted. Call
  /// [resume] afterwards.
  Future<void> erase(String uid) {
    _suspended = true;
    return _queue(() async {
      await _store.deleteAll(uid).timeout(patience);
      await _remove();
    });
  }

  Future<void> resume() {
    _suspended = false;
    return sync();
  }

  void dispose() => _refresh?.cancel();
}
