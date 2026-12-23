import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_state.dart';
import 'auth_service.dart';
import 'local_store.dart';
import 'push_service.dart';

final pushServiceProvider = Provider<PushService>(
  (_) => PushService(FirebaseMessaging.instance),
);

/// Связка входа, Firestore и push: что происходит при входе, запуске и выходе.
class Account {
  Account(this._ref) {
    _store.onMerged = _onMerged;
  }
  final Ref _ref;

  LocalStore get _store => _ref.read(localStoreProvider);

  /// Слияние с облаком изменило данные — перечитываем только их.
  void _onMerged(String key) {
    switch (key) {
      case 'session':
        _ref.invalidate(sessionProvider);
        _dropPrivateChats();
      case 'practices':
        _ref.invalidate(practicesProvider);
      case 'journal':
        _ref.invalidate(journalProvider);
      case 'my_prayers':
        _ref.invalidate(myPrayersProvider);
      case 'favorite_prayers':
        _ref.invalidate(favoritePrayersProvider);
      case 'reader_marks':
        _ref.invalidate(readerMarksProvider);
      case 'reading_progress':
        _ref.invalidate(readingProgressProvider);
    }
  }

  /// «Приватный AI» включён (в том числе на другом устройстве) — бесед не храним.
  void _dropPrivateChats() {
    if (!_ref.read(sessionProvider).privateAi) return;
    _ref.read(chatHistoryProvider.notifier).clear();
    _ref.read(aiCacheProvider.notifier).clear();
  }

  /// После входа: подтянуть данные из Firestore и обновить профиль.
  Future<void> onSignedIn(User user) async {
    try {
      // Не успели — слияние закончится в фоне, данные обновятся сами.
      await _store.attachCloud(user.uid).timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('Firestore onSignedIn: $e');
    }
    unawaited(
      FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set({
            'name': user.displayName,
            'email': user.email,
            'providers': [for (final p in user.providerData) p.providerId],
            'lastLoginAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .catchError((Object e) {
            debugPrint('Firestore profile update: $e');
          }),
    );
    unawaited(
      _ref.read(pushServiceProvider).saveToken().catchError((Object e) {
        debugPrint('Push saveToken: $e');
      }),
    );
  }

  /// При запуске: если человек уже вошёл — подключить облако и уведомления.
  Future<void> restore() async {
    // Старые версии сохраняли ответы и в приватном режиме.
    _dropPrivateChats();
    var session = _ref.read(sessionProvider);
    final user = FirebaseAuth.instance.currentUser;
    try {
      if (user != null && session.signedIn) {
        await _store.attachCloud(user.uid).timeout(const Duration(seconds: 8));
      }
    } catch (e) {
      debugPrint('Firestore: $e');
    }
    session = _ref.read(sessionProvider);
    if (session.onboarded && session.pushEnabled) {
      await _ref.read(pushServiceProvider).init(session: session);
    }
  }

  /// Дослать записи перед выходом. false — часть ещё только на телефоне.
  Future<bool> saveBeforeSignOut() async {
    if (_store.uid == null) return false;
    return _store.flush();
  }

  /// Без сети ответ Firestore может не прийти никогда — выход его не ждёт.
  Future<void> _resetPush() => _ref
      .read(pushServiceProvider)
      .reset()
      .timeout(const Duration(seconds: 5), onTimeout: () {});

  Future<void> signOut() async {
    await _resetPush();
    await _ref.read(authServiceProvider).signOut();
    _store.detachCloud();
    await _ref.read(sessionProvider.notifier).signOut();
  }

  /// Удаление аккаунта и всех данных в Firestore (App Store 5.1.1(v)).
  Future<void> deleteAccount({
    Future<String?> Function()? promptPassword,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      if (user.isAnonymous) {
        // Анонимная сессия создаётся только для прокси AI/TTS и не имеет облачных данных.
        await user.delete().catchError((_) {});
      } else {
        await _ref
            .read(authServiceProvider)
            .deleteAccount(
              beforeDelete: () => _store.deleteCloudData(user.uid),
              promptPassword: promptPassword,
            );
      }
    }
    await _resetPush();
    _store.detachCloud();
    await _ref.read(sessionProvider.notifier).signOut();
  }
}

final accountProvider = Provider<Account>(Account.new);
