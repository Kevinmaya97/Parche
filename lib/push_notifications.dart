import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Registra dispositivos Android por cuenta. Los avisos se generan en el servidor.
class PushNotifications {
  PushNotifications._();

  static final instance = PushNotifications._();

  final FirebaseFirestore _db = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'parche',
  );
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  String? _uid;
  String? _token;
  int _generation = 0;

  Future<void> start(
    String uid, {
    required void Function(String title, String body) onForeground,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_uid == uid) return;
    await stop();
    _uid = uid;
    final generation = ++_generation;

    final settings = await FirebaseMessaging.instance.requestPermission();
    if (_uid != uid || generation != _generation) return;
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return;
    }

    // FCM Admin usa tokens de registro; la API nueva de FID aún no es
    // intercambiable con sendEachForMulticast en esta integración.
    // ignore: deprecated_member_use
    _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen(
      (token) => unawaited(_saveToken(uid, token, generation)),
    );
    _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
      if (_uid != uid) return;
      final notification = message.notification;
      if (notification != null) {
        onForeground(notification.title ?? 'Parche', notification.body ?? '');
      }
    });
    // ignore: deprecated_member_use
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) await _saveToken(uid, token, generation);
  }

  Future<void> _saveToken(String uid, String token, int generation) async {
    if (_uid != uid || generation != _generation || token.isEmpty) return;
    if (_token == token) return;
    final previous = _token;
    final devices =
        _db.collection('push_tokens').doc(uid).collection('devices');
    final id = sha256.convert(utf8.encode(token)).toString();
    await devices.doc(id).set({
      'uid': uid,
      'token': token,
      'platform': 'android',
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (_uid != uid || generation != _generation) {
      await devices.doc(id).delete();
      return;
    }
    _token = token;
    if (previous != null && previous != token) {
      await devices
          .doc(sha256.convert(utf8.encode(previous)).toString())
          .delete();
    }
  }

  Future<void> stop() async {
    _generation++;
    final uid = _uid;
    final token = _token;
    _uid = null;
    _token = null;
    await _tokenSubscription?.cancel();
    await _messageSubscription?.cancel();
    _tokenSubscription = null;
    _messageSubscription = null;
    if (uid != null && token != null) {
      final id = sha256.convert(utf8.encode(token)).toString();
      await _db
          .collection('push_tokens')
          .doc(uid)
          .collection('devices')
          .doc(id)
          .delete();
    }
  }
}
