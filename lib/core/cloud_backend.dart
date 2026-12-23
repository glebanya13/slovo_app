import 'package:cloud_firestore/cloud_firestore.dart';

/// Облачное хранилище данных пользователя (в тестах подменяется).
abstract interface class CloudBackend {
  /// Все данные пользователя с сервера; без сети — ошибка.
  Future<Map<String, Object?>> fetchAll(String uid);

  /// Атомарно: прочитать значение, слить и записать. Без сети — ошибка.
  Future<void> update(
    String uid,
    String key,
    Object? Function(Object? remote) merge,
  );

  Future<void> deleteAll(String uid);
}

/// `users/{uid}/data/{key}` → `{value, updatedAt}`.
class FirestoreBackend implements CloudBackend {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _data(String uid) =>
      _db.collection('users').doc(uid).collection('data');

  @override
  Future<Map<String, Object?>> fetchAll(String uid) async {
    final snap = await _data(uid).get(const GetOptions(source: Source.server));
    return {for (final d in snap.docs) d.id: d.data()['value']};
  }

  @override
  Future<void> update(
    String uid,
    String key,
    Object? Function(Object? remote) merge,
  ) => _db.runTransaction((tx) async {
    final ref = _data(uid).doc(key);
    final snap = await tx.get(ref);
    tx.set(ref, {
      'value': merge(snap.data()?['value']),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  });

  @override
  Future<void> deleteAll(String uid) async {
    final batch = _db.batch();
    for (final doc in (await _data(uid).get()).docs) {
      batch.delete(doc.reference);
    }
    batch.delete(_db.collection('users').doc(uid));
    await batch.commit();
  }
}
