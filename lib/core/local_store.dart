import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_backend.dart';
import 'sync_merge.dart';

/// Хранилище данных пользователя.
///
/// Локально: SharedPreferences, чувствительное (дневник, исповедь, беседы) —
/// в Keychain / Android Keystore. Для вошедшего пользователя ключи из
/// [syncedKeys] синхронизируются с Firestore: `users/{uid}/data/{key}`.
///
/// Облако никогда не перезаписывается вслепую: изменения сливаются с ним
/// трёхсторонне (последняя общая версия, телефон, облако), поэтому записи гостя
/// и записи с других устройств не теряются.
class LocalStore {
  LocalStore._(this._prefs, this._secure, this._secureCache, this._cloud);

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secure;
  final Map<String, String> _secureCache;
  final CloudBackend _cloud;

  static const _secureOptions = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  /// Ключи защищённых данных — читаются один раз при запуске.
  static const secureKeys = [
    'journal',
    'confession_list',
    'my_prayers',
    'ai_cache',
    'chat_history',
    'journal_draft',
    'sync_base_journal',
    'sync_base_my_prayers',
  ];

  /// Единственные ключи, которые можно отправлять в Firestore. Всё остальное
  /// (беседы с AI, их кэш, список к исповеди) остаётся на устройстве.
  static const syncedKeys = [
    'session',
    'practices',
    'journal',
    'my_prayers',
    'reader_marks',
    'reading_progress',
    'favorite_prayers',
  ];

  String? _uid;
  String? get uid => _uid;

  /// Вызывается, когда слияние с облаком изменило локальные данные.
  void Function(String key)? onMerged;

  final _dirty = <String>{};
  final _pushing = <String, Future<void>>{};
  DateTime? _lastPull;

  /// Есть изменения, которые ещё не дошли до облака.
  bool get hasUnsynced => _uid != null && _dirty.isNotEmpty;

  static const _baseUidKey = 'sync_base_uid';
  static String _baseKey(String key) => 'sync_base_$key';

  static const _installFlag = 'slovo_has_launched_before';

  static Future<LocalStore> open({CloudBackend? cloud}) async {
    final prefs = await SharedPreferences.getInstance();
    // Старые версии теряли флаг при выходе из аккаунта, поэтому непустые
    // настройки тоже означают, что приложение уже запускали.
    final isFreshInstall =
        prefs.getBool(_installFlag) != true && prefs.getKeys().isEmpty;
    final cache = <String, String>{};
    for (final k in secureKeys) {
      try {
        if (isFreshInstall) {
          // Keychain переживает удаление приложения на iOS — очищаем при чистой установке.
          await _secureOptions.delete(key: k);
        } else {
          var v = await _secureOptions.read(key: k);
          if (v == null) {
            final legacy = prefs.getString(k);
            if (legacy != null) {
              await _secureOptions.write(key: k, value: legacy);
              await prefs.remove(k);
              v = legacy;
            }
          }
          if (v != null) cache[k] = v;
        }
      } catch (_) {
        // Хранилище недоступно (например, после переустановки) — начинаем с пустого.
      }
    }
    // Без самих данных база бесполезна: пропажа выглядела бы как удаление.
    for (final k in secureKeys) {
      if (!cache.containsKey(k)) cache.remove(_baseKey(k));
    }
    await prefs.setBool(_installFlag, true);
    return LocalStore._(
      prefs,
      _secureOptions,
      cache,
      cloud ?? FirestoreBackend(),
    );
  }

  Object? readJson(String key) {
    final raw = secureKeys.contains(key)
        ? _secureCache[key]
        : _prefs.getString(key);
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeLocal(String key, Object? value) async {
    final raw = jsonEncode(value);
    if (secureKeys.contains(key)) {
      _secureCache[key] = raw;
      await _secure.write(key: key, value: raw);
    } else {
      await _prefs.setString(key, raw);
    }
  }

  Future<void> writeJson(String key, Object? value) async {
    final synced = _uid != null && syncedKeys.contains(key);
    if (synced) _dirty.add(key);
    await _writeLocal(key, value);
    if (synced) unawaited(_push(key));
  }

  /// Подключение облака после входа: данные телефона и облака объединяются.
  Future<void> attachCloud(String uid) async {
    if (_prefs.getString(_baseUidKey) != uid) {
      for (final key in syncedKeys) {
        await _removeLocal(_baseKey(key));
      }
      await _prefs.setString(_baseUidKey, uid);
    }
    _uid = uid;
    _dirty.addAll(syncedKeys);
    await pull();
  }

  /// Забрать изменения с других устройств и отправить свои.
  Future<void> pull() async {
    final uid = _uid;
    if (uid == null) return;
    // Только с сервера: устаревший кэш выглядел бы как удаление записей.
    final remote = await _cloud.fetchAll(uid);
    if (_uid != uid) return;
    _lastPull = DateTime.now();
    for (final key in syncedKeys) {
      // За это время могли выйти из аккаунта.
      if (_uid != uid) return;
      // Идёт отправка — она сама сольёт свежую версию.
      if (_pushing.containsKey(key)) continue;
      final value = remote[key];
      final local = readJson(key);
      if (value == null && local == null) {
        _dirty.remove(key);
        continue;
      }
      final merged = _merge(key, local, value);
      if (sameJson(merged.cloud, value)) {
        await _commit(uid, key, local, merged);
      } else {
        _dirty.add(key);
        unawaited(_push(key));
      }
    }
  }

  /// При возврате в приложение: досылаем изменения и изредка обновляемся.
  Future<void> refresh() async {
    final last = _lastPull;
    final stale =
        last == null ||
        DateTime.now().difference(last) > const Duration(minutes: 1);
    if (_uid == null || (!stale && _dirty.isEmpty)) return;
    try {
      await pull();
    } catch (e) {
      debugPrint('Firestore: обновление отложено: $e');
    }
  }

  /// Дослать изменения. true — всё сохранено в облаке.
  Future<bool> flush({Duration timeout = const Duration(seconds: 6)}) async {
    if (!hasUnsynced) return true;
    try {
      await Future.wait([
        for (final key in _dirty.toList()) _push(key),
      ]).timeout(timeout);
    } on TimeoutException {
      return false;
    }
    return !hasUnsynced;
  }

  /// Отправки одного ключа идут строго по очереди.
  Future<void> _push(String key) =>
      _pushing[key] ??= _pushLoop(key).whenComplete(() {
        _pushing.remove(key);
      });

  Future<void> _pushLoop(String key) async {
    while (_dirty.contains(key)) {
      final uid = _uid;
      if (uid == null) return;
      final sent = readJson(key);
      if (sent == null) {
        _dirty.remove(key);
        return;
      }
      late MergeResult merged;
      try {
        await _cloud.update(uid, key, (remote) {
          merged = _merge(key, sent, remote);
          return merged.cloud;
        });
        if (_uid != uid) return;
        await _commit(uid, key, sent, merged);
      } catch (e) {
        // Нет сети: ключ остаётся в _dirty и уйдёт при следующей попытке.
        debugPrint('Firestore: $key будет отправлен позже: ${e.runtimeType}');
        return;
      }
    }
  }

  MergeResult _merge(String key, Object? local, Object? remote) => mergeForSync(
    key,
    base: readJson(_baseKey(key)),
    local: local,
    remote: remote,
  );

  /// Запомнить общую с облаком версию и обновить локальную копию.
  Future<void> _commit(
    String uid,
    String key,
    Object? sent,
    MergeResult merged,
  ) async {
    final current = readJson(key);
    var next = merged.local;
    if (sameJson(current, sent)) {
      _dirty.remove(key);
    } else {
      // Пока шла отправка, человек что-то изменил — накладываем поверх.
      next = mergeForSync(
        key,
        base: cloudView(key, sent),
        local: current,
        remote: merged.cloud,
      ).local;
      _dirty.add(key);
      if (!_pushing.containsKey(key)) unawaited(_push(key));
    }
    final changed = !sameJson(current, next);
    // Сначала данные, потом база: сбой между ними не превратится в удаление.
    if (changed) {
      final write = _writeLocal(key, next);
      onMerged?.call(key);
      await write;
    }
    if (_uid == uid) await _writeLocal(_baseKey(key), merged.cloud);
  }

  void detachCloud() {
    _uid = null;
    _dirty.clear();
    _lastPull = null;
  }

  /// Удаление данных пользователя из Firestore (удаление аккаунта).
  Future<void> deleteCloudData(String uid) async {
    // Сначала отключаемся, чтобы фоновая отправка не создала данные заново.
    detachCloud();
    await Future.wait(
      _pushing.values.toList(),
    ).timeout(const Duration(seconds: 10), onTimeout: () => const []);
    await _cloud.deleteAll(uid);
  }

  Future<void> _removeLocal(String key) async {
    if (secureKeys.contains(key)) {
      _secureCache.remove(key);
      await _secure.delete(key: key);
    } else {
      await _prefs.remove(key);
    }
  }

  Future<void> clearAll() async {
    await _prefs.clear();
    // Иначе следующий запуск примет себя за первую установку и сотрёт Keychain.
    await _prefs.setBool(_installFlag, true);
    _secureCache.clear();
    for (final k in secureKeys) {
      await _secure.delete(key: k);
    }
    try {
      final ttsDir = Directory(
        '${(await getApplicationCacheDirectory()).path}/tts',
      );
      if (await ttsDir.exists()) await ttsDir.delete(recursive: true);
    } catch (_) {}
  }
}

final localStoreProvider = Provider<LocalStore>(
  (_) => throw UnimplementedError('LocalStore не инициализирован'),
);
