import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slovo_app/app/theme.dart';
import 'package:slovo_app/core/gemini_service.dart' show GeminiException;
import 'package:slovo_app/core/local_store.dart';
import 'package:slovo_app/core/narration.dart';
import 'package:slovo_app/core/tts_service.dart';
import 'package:slovo_app/design/listen_sheet.dart';
import 'package:slovo_app/state/app_state.dart';

class FakeOutput implements NarrationOutput {
  final queue = <String>[];
  final resumed = <int>[];
  final _events = StreamController<void>.broadcast();

  @override
  int index = 0;
  @override
  bool ended = false;

  /// Как у just_audio: новый слушатель сразу получает последнее событие.
  @override
  Stream<void> get changes async* {
    yield null;
    yield* _events.stream;
  }

  /// Текущий фрагмент доиграл.
  void finishChunk() {
    index + 1 < queue.length ? index++ : ended = true;
    _events.add(null);
  }

  @override
  Future<void> start(String path) async => queue.add(path);
  @override
  Future<void> add(String path) async => queue.add(path);
  @override
  Future<void> resumeAt(int i) async {
    resumed.add(i);
    index = i;
    ended = false;
  }
}

class FailingTts extends TtsService {
  @override
  Future<File> synthesize(String text, TtsVoice voice) async =>
      throw GeminiException('Озвучка временно недоступна');
}

void main() {
  group('очередь фрагментов', () {
    late FakeOutput output;
    late List<String> loaded;
    setUp(() {
      output = FakeOutput();
      loaded = [];
    });

    Narration make(int count, {Future<String> Function(String chunk)? load}) =>
        Narration(
          chunks: [for (var i = 0; i < count; i++) '$i'],
          load: (c) {
            loaded.add(c);
            return load?.call(c) ?? Future.value(c);
          },
          output: output,
          retryDelay: Duration.zero,
        );

    test('следующие фрагменты готовы, пока звучит первый', () async {
      final n = make(6);
      unawaited(n.fill());
      await pumpEventQueue();
      // Первый ещё не доиграл, лишнего (за деньги) не загружено.
      expect(output.queue, ['0', '1', '2']);
      output.finishChunk();
      await pumpEventQueue();
      expect(output.queue, ['0', '1', '2', '3']);
      while (!output.ended) {
        output.finishChunk();
        await pumpEventQueue();
      }
      expect(output.queue, ['0', '1', '2', '3', '4', '5']);
      expect(n.hasMore, isFalse);
      expect(output.resumed, isEmpty);
      n.dispose();
    });

    test('после медленной сети продолжает сама', () async {
      final slow = Completer<String>();
      final n = make(2, load: (c) => c == '1' ? slow.future : Future.value(c));
      unawaited(n.fill());
      await pumpEventQueue();
      output.finishChunk();
      expect(output.ended, isTrue);
      slow.complete('1');
      await pumpEventQueue();
      expect(output.resumed, [1]);
      n.dispose();
    });

    test('повторяет сбой, затем продолжает с того же места', () async {
      var broken = true;
      final n = make(
        3,
        load: (c) async =>
            c == '1' && broken ? throw GeminiException('нет сети') : c,
      );
      await n.fill();
      expect(loaded, ['0', '1', '1']);
      expect(n.error, 'нет сети');
      expect(n.hasMore, isTrue);
      broken = false;
      await n.fill();
      expect(n.error, isNull);
      expect(output.queue, ['0', '1', '2']);
      n.dispose();
    });

    test('после закрытия ничего не загружает', () async {
      final n = make(9);
      final done = n.fill();
      await pumpEventQueue();
      n.dispose();
      await done;
      output.finishChunk();
      await pumpEventQueue();
      expect(loaded, hasLength(3));
    });
  });

  group('файлы озвучки', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('tts_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    TtsService service(Stream<List<int>> Function(int call) body) {
      var call = 0;
      return TtsService(
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(body(call++), 200),
        ),
        cacheDir: () async => dir,
        idToken: () async => 'token',
      );
    }

    test('оборванная загрузка не остаётся в кэше', () async {
      Stream<List<int>> body(int call) async* {
        yield [1, 2];
        if (call == 0) throw const SocketException('обрыв');
        yield [3, 4];
      }

      final tts = service(body);
      await expectLater(
        tts.synthesize('текст', TtsVoice.primary),
        throwsA(isA<GeminiException>()),
      );
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
      final file = await tts.synthesize('текст', TtsVoice.primary);
      expect(file.readAsBytesSync(), [1, 2, 3, 4]);
    });

    test('недокачанный файл не выдаётся за готовый', () async {
      final body = StreamController<List<int>>();
      var calls = 0;
      final tts = service((_) {
        calls++;
        return body.stream;
      });
      final first = tts.synthesize('текст', TtsVoice.primary);
      body.add([1, 2]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final second = tts.synthesize('текст', TtsVoice.primary);
      body.add([3]);
      await body.close();
      expect((await first).readAsBytesSync(), [1, 2, 3]);
      expect((await second).readAsBytesSync(), [1, 2, 3]);
      // Готовый файл берётся из кэша без нового запроса.
      await tts.synthesize('текст', TtsVoice.primary);
      expect(calls, 1);
    });
  });

  test('первый фрагмент короткий, следующие крупнее, текст не теряется', () {
    final text = List.generate(200, (i) => 'Предложение номер $i.').join(' ');
    final chunks = TtsService.chunkText(text);
    expect(chunks.first.length, lessThanOrEqualTo(TtsService.chunkTarget));
    expect(chunks[1].length, greaterThan(TtsService.chunkTarget));
    expect(chunks[1].length, lessThanOrEqualTo(TtsService.nextChunkTarget));
    expect(chunks.join(' '), text);
  });

  testWidgets('шторка показывает ошибку первого фрагмента', (t) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final store = (await t.runAsync(LocalStore.open))!;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          ttsServiceProvider.overrideWithValue(FailingTts()),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: AppTheme.light().extensions.values),
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () {
                ref
                    .read(sessionProvider.notifier)
                    .update((s) => s.copyWith(aiConsent: true));
                showListenSheet(context, ref, title: 'Глава', text: 'Текст.');
              },
              child: const Text('слушать'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('слушать'));
    await t.pumpAndSettle();
    expect(find.text('Озвучка временно недоступна'), findsOneWidget);
    expect(find.text('Попробовать ещё раз'), findsOneWidget);
  });
}
