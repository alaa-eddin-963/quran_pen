import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/data/account_service.dart';
import '../../settings/data/app_settings.dart';
import 'notification_prefs.dart';

/// Posts [body] with the reader's ID token; true when the server took it.
typedef PushPost = Future<bool> Function(Uri url, String idToken, String body);

/// The signed-in reader's Firebase ID token (replaced in tests).
final idTokenProvider = Provider<Future<String?> Function()>(
  (ref) =>
      () async => FirebaseAuth.instance.currentUser?.getIdToken(),
);

final pushPostProvider = Provider<PushPost>((ref) => _post);

Future<bool> _post(Uri url, String idToken, String body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.postUrl(url);
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
    request.write(body);
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode == 200;
  } finally {
    client.close();
  }
}

final pushSenderProvider = Provider<PushSender>(PushSender.new);

/// Tells the push server that this reader did something friends may want to
/// hear about. The server checks it against Firestore, so call these only
/// after the matching write has succeeded. Failures are only logged.
class PushSender {
  PushSender(this._ref);
  final Ref _ref;

  static const timeout = Duration(seconds: 20);
  static const _toldKey = 'push.toldDay';

  bool _telling = false;

  /// Today's goal is met and the summary saying so is published. Sent once a
  /// day; a failure is tried again on the next call.
  Future<void> finished(String day) async {
    final uid = _ref.read(accountServiceProvider).current?.uid;
    if (uid == null || _telling) return;
    final prefs = _ref.read(sharedPrefsProvider);
    final told = '$uid $day';
    if (prefs.getString(_toldKey) == told) return;
    _telling = true;
    try {
      if (await _send({'type': 'finished'})) {
        await prefs.setString(_toldKey, told);
      }
    } finally {
      _telling = false;
    }
  }

  /// A nudge or cheer to [friendUid] was just stored.
  Future<void> nudge(String friendUid) =>
      _send({'type': 'nudge', 'to': friendUid});

  Future<bool> _send(Map<String, String> message) async {
    final url = _ref.read(pushServerUrlProvider);
    if (url.isEmpty) return false;
    try {
      final token = await _ref.read(idTokenProvider)().timeout(timeout);
      if (token == null) return false;
      return await _ref
          .read(pushPostProvider)(Uri.parse(url), token, jsonEncode(message))
          .timeout(timeout);
    } on Object catch (e) {
      debugPrint('Friends not told: $e');
      return false;
    }
  }
}
