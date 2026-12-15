import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_pen/features/account/data/account_service.dart';
import 'package:quran_pen/features/settings/data/app_settings.dart';
import 'package:quran_pen/features/sync/data/position_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One account's stored position, with the rule of firestore.rules: an
/// update must be newer than what is stored.
class FakeCloud implements PositionStore {
  ReadingPosition? value;
  var writes = 0;
  final _listeners = <StreamController<ReadingPosition?>>[];

  @override
  Stream<ReadingPosition?> watch(String uid) {
    late final StreamController<ReadingPosition?> c;
    c = StreamController<ReadingPosition?>(
      onListen: () => c.add(value),
      onCancel: () {
        _listeners.remove(c);
      },
    );
    _listeners.add(c);
    return c.stream;
  }

  void _set(ReadingPosition? p) {
    value = p;
    for (final c in _listeners) {
      c.add(p);
    }
  }

  @override
  Future<void> save(String uid, ReadingPosition p) async {
    final old = value;
    if (old != null && !p.readAt.isAfter(old.readAt)) {
      throw StateError('permission-denied');
    }
    writes++;
    _set(p);
  }

  @override
  Future<void> delete(String uid) async => _set(null);
}

class SignedIn implements AccountService {
  static const account = Account(uid: 'me');
  @override
  Account? get current => account;
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

/// A device signed in to the account, with its own saved settings.
Future<ProviderContainer> device(
  FakeCloud cloud, [
  Map<String, Object> saved = const {},
]) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      accountServiceProvider.overrideWithValue(SignedIn()),
      accountProvider.overrideWith((_) => Stream.value(SignedIn.account)),
      positionStoreProvider.overrideWithValue(cloud),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void start(FakeAsync time, ProviderContainer c) {
  c.listen(positionSyncProvider, (_, _) {});
  time.flushMicrotasks();
}

void turnTo(ProviderContainer c, int page) =>
    c.read(settingsProvider.notifier).setLastReadPage(page);

int pageOf(ProviderContainer c) => c.read(settingsProvider).lastReadPage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pages read on one device continue on the other', () async {
    final cloud = FakeCloud();
    final phone = await device(cloud);
    final tablet = await device(cloud);
    fakeAsync((time) {
      start(time, phone);
      start(time, tablet);
      for (var p = 2; p <= 11; p++) {
        turnTo(phone, p);
        time.elapse(const Duration(seconds: 1));
      }
      expect(cloud.writes, 0, reason: 'not a write per page');
      time.elapse(PositionSync.delay);
      expect(cloud.writes, 1);
      expect(pageOf(tablet), 11);

      // Newest wins, not highest: going back syncs too.
      turnTo(tablet, 5);
      time.elapse(PositionSync.delay);
      expect(pageOf(phone), 5);
      expect(cloud.writes, 2, reason: 'no echo back and forth');
    });
  });

  test('leaving the app sends the page at once', () async {
    final cloud = FakeCloud();
    final phone = await device(cloud);
    fakeAsync((time) {
      start(time, phone);
      turnTo(phone, 30);
      phone.read(positionSyncProvider).flush();
      time.flushMicrotasks();
      expect(cloud.value!.page, 30);
    });
  });

  test('a newer local page is sent; an older cloud one is ignored', () async {
    final cloud = FakeCloud()..value = ReadingPosition(3, DateTime(2026, 1, 1));
    final phone = await device(cloud, {
      'lastReadPage': 40,
      'lastReadAt': DateTime(2026, 2, 1).millisecondsSinceEpoch,
    });
    fakeAsync((time) {
      start(time, phone);
      expect(pageOf(phone), 40);
      expect(cloud.value!.page, 40);
    });
  });

  test('a page saved before this update is offered, but gives way', () async {
    final cloud = FakeCloud();
    final old = await device(cloud, {'lastReadPage': 200});
    fakeAsync((time) {
      start(time, old);
      expect(cloud.value!.page, 200);
    });

    cloud.value = ReadingPosition(12, DateTime(2026, 1, 1));
    final other = await device(cloud, {'lastReadPage': 300});
    fakeAsync((time) {
      start(time, other);
      expect(pageOf(other), 12);
    });
  });

  test('a slow clock still syncs after seeing the newer position', () async {
    final ahead = DateTime.now().add(const Duration(days: 1));
    final cloud = FakeCloud()..value = ReadingPosition(50, ahead);
    final slow = await device(cloud);
    fakeAsync((time) {
      start(time, slow);
      expect(pageOf(slow), 50);
      turnTo(slow, 51);
      time.elapse(PositionSync.delay);
      expect(cloud.value!.page, 51);
    });
  });

  test('account deletion deletes the position and nothing writes it back', () async {
    final cloud = FakeCloud();
    final phone = await device(cloud);
    final tablet = await device(cloud);
    fakeAsync((time) {
      start(time, phone);
      start(time, tablet);
      turnTo(phone, 9);
      time.elapse(PositionSync.delay);

      phone.read(positionSyncProvider).erase('me');
      time.flushMicrotasks();
      turnTo(phone, 10);
      turnTo(tablet, 11);
      time.elapse(PositionSync.delay);
      expect(cloud.value, isNull);

      // Deletion cancelled: syncing carries on. Which of the two later pages
      // wins depends on which was turned in a later millisecond.
      phone.read(positionSyncProvider).resume();
      time.flushMicrotasks();
      expect(cloud.value!.page, anyOf(10, 11));
    });
  });
}
