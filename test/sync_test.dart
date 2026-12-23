import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slovo_app/core/cloud_backend.dart';
import 'package:slovo_app/core/local_store.dart';
import 'package:slovo_app/core/sync_merge.dart';
import 'package:slovo_app/state/app_state.dart';

class FakeCloud implements CloudBackend {
  final data = <String, Object?>{};
  bool online = true;

  /// Если задан, чтение ждёт его завершения (медленная сеть).
  Completer<void>? gate;

  Object? _copy(Object? v) => v == null ? null : jsonDecode(jsonEncode(v));

  @override
  Future<Map<String, Object?>> fetchAll(String uid) async {
    await gate?.future;
    if (!online) throw Exception('offline');
    return {for (final e in data.entries) e.key: _copy(e.value)};
  }

  @override
  Future<void> update(
    String uid,
    String key,
    Object? Function(Object? remote) merge,
  ) async {
    await Future<void>.delayed(Duration.zero);
    if (!online) throw Exception('offline');
    data[key] = _copy(merge(_copy(data[key])));
  }

  @override
  Future<void> deleteAll(String uid) async => data.clear();
}

Map<String, Object?> entry(int day, String text) => {
  'date': DateTime(2026, 1, day).toIso8601String(),
  'text': text,
  'mood': 2,
};

List<Object?> texts(Object? journal) => [
  for (final e in journal as List) (e as Map)['text'],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeCloud cloud;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    cloud = FakeCloud();
  });

  Future<LocalStore> open() => LocalStore.open(cloud: cloud);

  group('запуск', () {
    test('записи после выхода переживают перезапуск', () async {
      final store = await open();
      await store.clearAll();
      await store.writeJson('journal', [entry(1, 'новая')]);
      await store.writeJson('confession_list', ['грех']);
      final again = await open();
      expect(texts(again.readJson('journal')), ['новая']);
      expect(again.readJson('confession_list'), ['грех']);
    });

    test('флаг, потерянный старой версией, не стирает записи', () async {
      SharedPreferences.setMockInitialValues({'session': '{}'});
      FlutterSecureStorage.setMockInitialValues({
        'journal': jsonEncode([entry(1, 'старая')]),
      });
      expect(texts((await open()).readJson('journal')), ['старая']);
    });

    test('чистая установка очищает Keychain', () async {
      FlutterSecureStorage.setMockInitialValues({'journal': '[]'});
      expect((await open()).readJson('journal'), isNull);
    });

    test('история чата переезжает в защищённое хранилище', () async {
      SharedPreferences.setMockInitialValues({
        'slovo_has_launched_before': true,
        'chat_history': '[1]',
      });
      final store = await open();
      expect(store.readJson('chat_history'), [1]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('chat_history'), isNull);
    });
  });

  group('синхронизация', () {
    test('дневник гостя объединяется с облачным', () async {
      cloud.data['journal'] = [entry(1, 'облако')];
      final store = await open();
      await store.writeJson('journal', [entry(2, 'гость')]);
      await store.attachCloud('u');
      expect(await store.flush(), isTrue);
      expect(texts(store.readJson('journal')), ['гость', 'облако']);
      expect(texts(cloud.data['journal']), ['гость', 'облако']);
    });

    test('запись во время медленного входа не затирает облако', () async {
      cloud.data['journal'] = [entry(1, 'облако')];
      cloud.gate = Completer();
      final store = await open();
      final attach = store.attachCloud('u');
      await pumpEventQueue();
      await store.writeJson('journal', [entry(2, 'новая')]);
      cloud.gate!.complete();
      await attach;
      expect(await store.flush(), isTrue);
      expect(texts(cloud.data['journal']), ['новая', 'облако']);
      expect(texts(store.readJson('journal')), ['новая', 'облако']);
    });

    test('удаление и запись с другого устройства сохраняются оба', () async {
      final store = await open();
      await store.writeJson('journal', [entry(2, 'б'), entry(1, 'а')]);
      await store.attachCloud('u');
      await store.flush();
      cloud.data['journal'] = [
        entry(3, 'планшет'),
        ...cloud.data['journal']! as List,
      ];
      await store.writeJson('journal', [entry(2, 'б')]);
      await store.flush();
      expect(texts(cloud.data['journal']), ['планшет', 'б']);
      expect(texts(store.readJson('journal')), ['планшет', 'б']);
    });

    test('без сети flush сообщает о несохранённом, потом досылает', () async {
      final store = await open();
      await store.attachCloud('u');
      cloud.online = false;
      await store.writeJson('journal', [entry(1, 'офлайн')]);
      expect(await store.flush(), isFalse);
      cloud.online = true;
      await store.refresh();
      expect(await store.flush(), isTrue);
      expect(texts(cloud.data['journal']), ['офлайн']);
    });

    test('офлайн-запись доходит после перезапуска', () async {
      final store = await open();
      await store.attachCloud('u');
      cloud.online = false;
      await store.writeJson('journal', [entry(1, 'офлайн')]);
      await store.flush();
      cloud.online = true;
      final again = await open();
      await again.attachCloud('u');
      await again.flush();
      expect(texts(cloud.data['journal']), ['офлайн']);
    });

    test('ответ облака после выхода не возвращает данные', () async {
      cloud.data['journal'] = [entry(1, 'чужая')];
      cloud.gate = Completer();
      final store = await open();
      final attach = store.attachCloud('u');
      await pumpEventQueue();
      store.detachCloud();
      await store.clearAll();
      cloud.gate!.complete();
      await attach;
      expect(store.readJson('journal'), isNull);
    });

    test('чат, кэш AI и список к исповеди не уходят в облако', () async {
      final store = await open();
      await store.attachCloud('u');
      for (final k in ['chat_history', 'ai_cache', 'confession_list']) {
        await store.writeJson(k, ['секрет']);
      }
      await store.flush();
      await pumpEventQueue();
      expect(cloud.data, isEmpty);
    });
  });

  group('согласие на традицию', () {
    Map<String, Object?> session(bool consent) => Session(
      tradition: Tradition.catholic,
      traditionConsent: consent,
    ).toJson();

    test('без согласия традиция остаётся на телефоне', () async {
      cloud.data['session'] = {'tradition': 'catholic'}; // из старой версии
      final store = await open();
      await store.writeJson('session', session(false));
      await store.attachCloud('u');
      await store.flush();
      expect(cloud.data['session'], isNot(contains('tradition')));
      expect((store.readJson('session') as Map)['tradition'], 'catholic');
    });

    test('согласие сохраняет, отзыв удаляет из облака', () async {
      final store = await open();
      await store.writeJson('session', session(true));
      await store.attachCloud('u');
      await store.flush();
      expect(cloud.data['session'], containsPair('tradition', 'catholic'));
      await store.writeJson('session', session(false));
      await store.flush();
      expect(cloud.data['session'], isNot(contains('tradition')));
      expect((store.readJson('session') as Map)['tradition'], 'catholic');
    });

    test('прежнее согласие на AI спрашивается заново', () {
      expect(Session.fromJson({'aiConsent': true}).aiConsent, isFalse);
      final s = Session.fromJson(const Session(aiConsent: true).toJson());
      expect(s.aiConsent, isTrue);
    });
  });

  test('слияние отметок: добавленное и снятое на разных устройствах', () {
    final r = mergeForSync(
      'reader_marks',
      base: {
        'ps:1': {
          'h': [1, 2],
          'b': false,
          'l': true,
        },
      },
      local: {
        'ps:1': {
          'h': [1, 2, 3],
          'b': false,
          'l': false,
        },
      },
      remote: {
        'ps:1': {
          'h': [2],
          'b': true,
          'l': true,
        },
      },
    );
    expect(r.cloud, {
      'ps:1': {
        'h': [2, 3],
        'b': true,
        'l': false,
      },
    });
  });

  test('приватный AI не хранит ответы и стирает прежние', () async {
    final store = await open();
    final c = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c.dispose);
    final cache = c.read(aiCacheProvider.notifier);
    void ask(String q) =>
        cache.put(question: q, answer: 'ответ', tradition: Tradition.orthodox);

    ask('до');
    expect(cache.get('до', Tradition.orthodox), isNotNull);
    c.read(sessionProvider.notifier).setPrivateAi(true);
    ask('после');
    expect(cache.get('до', Tradition.orthodox), isNull);
    expect(cache.get('после', Tradition.orthodox), isNull);
    expect(store.readJson('ai_cache'), isEmpty);
    expect(cache.get('Что такое Троица?', Tradition.orthodox), isNotNull);
  });
}
