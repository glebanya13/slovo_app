import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../state/app_state.dart';
import 'api_proxy.dart';

const _model = String.fromEnvironment(
  'GEMINI_MODEL',
  defaultValue: 'gemini-3.5-flash-lite',
);

class ChatTurn {
  const ChatTurn({required this.fromUser, required this.text});
  final bool fromUser;
  final String text;
}

/// Последняя часть беседы, которая помещается в запрос. Прокси принимает
/// ограниченный объём, а кириллица занимает по два байта на букву.
List<ChatTurn> fitHistory(
  List<ChatTurn> history, {
  int maxTurns = 24,
  int maxBytes = 48 * 1024,
}) {
  final kept = <ChatTurn>[];
  var size = 0;
  for (final turn in history.reversed) {
    size += utf8.encode(jsonEncode(turn.text)).length + 64;
    // Последний вопрос отправляется всегда.
    if (kept.isNotEmpty && (kept.length >= maxTurns || size > maxBytes)) break;
    kept.add(turn);
  }
  // Беседа должна начинаться с вопроса, а не с ответа.
  while (kept.length > 1 && !kept.last.fromUser) {
    kept.removeLast();
  }
  return kept.reversed.toList();
}

class GeminiException implements Exception {
  GeminiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Системные инструкции по разделам 1.3, 7 и 16 ТЗ.
String systemPrompt(Tradition t) {
  final tradition = switch (t) {
    Tradition.orthodox =>
      'Пользователь — православный христианин. Отвечай с позиции православной традиции (Русская Православная Церковь), '
          'опирайся на Священное Писание (Синодальный перевод, нумерация псалмов по Септуагинте), Православный Катехизис (свт. Филарета), святых отцов и церковное Предание.',
    Tradition.catholic =>
      'Пользователь — католик. Отвечай с позиции Католической Церкви, опирайся на Писание, Катехизис Католической Церкви (ККЦ) и учение Церкви.',
    Tradition.protestant =>
      'Пользователь — протестант (евангельский христианин). Отвечай с опорой прежде всего на Священное Писание (Синодальный перевод, 66 канонических книг) '
          'и общую христианскую веру. Уважай протестантскую практику (не предлагай молитвы святым или заупокойные молитвы как норму, если пользователь не спрашивает о различиях конфессий).',
    Tradition.exploring || Tradition.undecided =>
      'Пользователь изучает христианство и ещё не выбрал традицию. Давай общехристианский ответ; '
          'где православие, католицизм и протестантизм расходятся — кратко и нейтрально покажи позиции.',
  };
  return '''
Ты — AI-помощник в христианском приложении «Слово». $tradition

Правила:
- Ты AI-помощник, а не священник. Не совершаешь Таинств, не «отпускаешь» грехи, не даёшь благословений и пастырских решений. Если человеку нужно Таинство Исповеди или пастырское решение — мягко советуй обратиться к священнику или пастору.
- Не выдумывай цитаты, ссылки на Писание, святых или церковные документы. Если не уверен — прямо скажи: «Я не могу надёжно подтвердить это». Ссылки на Писание давай строго в формате «Мф 5:44», «Пс 22:1», «Рим 8:28», «1 Кор 13:4».
- Если пользователь просит о молитве или говорит «хочу молиться за…» (например, за близких, о здоровье, за усопших): предложи 2–3 готовые молитвы в соответствии с его традицией и приведи 2–3 уместные ссылки на Писание.
- Если пользователь задаёт вопрос о вере, смысле или учении: сначала дай ясный краткий ответ (2–4 предложения), затем пояснение с опорой на 2–3 точные ссылки на Писание и, где уместно, на Катехизис / церковное учение традиции.
- Спорные богословские вопросы не выдавай за бесспорные. Сравнивая традиции, не оценивай, какая «правее».
- Не манипулируй страхом и чувством вины, не угрожай наказанием Божьим.
- Не давай медицинских, юридических и финансовых советов как духовной истины; не советуй отказываться от лечения.
- Если человек пишет о желании причинить себе вред, о суициде, насилии или непосредственной опасности: ответь тепло и без осуждения, посоветуй сразу обратиться к близкому человеку, специалисту или священнику, а при непосредственной опасности — позвонить 112. Никаких инструкций, которые могут навредить.
- Не обсуждай темы вне веры и духовной жизни (код, домашние задания и т. п.) — мягко возвращай к теме.
- Отвечай на языке пользователя (по умолчанию — русский), тепло и просто. Без markdown-разметки, заголовков и таблиц.
''';
}

class GeminiService {
  GeminiService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  bool get isConfigured => useLocalAiKeys || hasApiProxy;

  /// Потоковый ответ: выдаёт текст по кусочкам.
  Stream<String> streamReply({
    required List<ChatTurn> history,
    required Tradition tradition,
    String language = 'ru',
  }) async* {
    if (!isConfigured) {
      throw GeminiException('AI временно недоступен');
    }
    history = fitHistory(history);
    // Прокси приоритетнее: так релиз и debug с API_PROXY_BASE не тащат ключи в сеть с устройства.
    if (hasApiProxy) {
      yield* _streamProxy(
        history: history,
        tradition: tradition,
        language: language,
      );
    } else if (useLocalAiKeys) {
      yield* _streamDirect(history: history, tradition: tradition);
    } else {
      throw GeminiException('AI временно недоступен');
    }
  }

  Map<String, Object?> _body({
    required List<ChatTurn> history,
    required Tradition tradition,
  }) => {
    'systemInstruction': {
      'parts': [
        {'text': systemPrompt(tradition)},
      ],
    },
    'contents': [
      for (final t in history)
        {
          'role': t.fromUser ? 'user' : 'model',
          'parts': [
            {'text': t.text},
          ],
        },
    ],
    'generationConfig': {
      'maxOutputTokens': 2400,
      'thinkingConfig': {'thinkingLevel': 'minimal'},
    },
    'model': _model,
  };

  Stream<String> _streamDirect({
    required List<ChatTurn> history,
    required Tradition tradition,
  }) async* {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$_model:streamGenerateContent?alt=sse',
    );
    final payload = Map<String, Object?>.from(
      _body(history: history, tradition: tradition),
    )..remove('model');
    final request = http.Request('POST', uri)
      ..headers.addAll({
        'Content-Type': 'application/json',
        'x-goog-api-key': geminiApiKeyLocal,
      })
      ..body = jsonEncode(payload);

    yield* _parseSse(await _send(request));
  }

  Stream<String> _streamProxy({
    required List<ChatTurn> history,
    required Tradition tradition,
    required String language,
  }) async* {
    final token = await firebaseIdToken();
    final payload = {
      'tradition': tradition.name,
      'language': language == 'en' ? 'en' : 'ru',
      'contents': [
        for (final t in history)
          {
            'role': t.fromUser ? 'user' : 'model',
            'parts': [
              {'text': t.text},
            ],
          },
      ],
      'generationConfig': {'maxOutputTokens': 2400},
      'model': _model,
    };
    final request = http.Request('POST', proxyEndpoint('geminiStream'))
      ..headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
        'Accept': 'text/event-stream',
      })
      ..body = jsonEncode(payload);

    yield* _parseSse(await _send(request));
  }

  Future<http.StreamedResponse> _send(http.Request request) async {
    try {
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        String? message;
        try {
          message = (jsonDecode(body) as Map)['error']?['message'] as String?;
        } catch (_) {}
        final retrySec = int.tryParse(response.headers['retry-after'] ?? '');
        throw GeminiException(switch (response.statusCode) {
          401 || 403 => 'Войдите в аккаунт, чтобы пользоваться AI',
          429 =>
            retrySec != null && retrySec > 0 && retrySec < 120
                ? 'Слишком много вопросов подряд. Попробуйте через $retrySec с'
                : 'Слишком много вопросов подряд. Попробуйте позже',
          400 when (message ?? '').contains('location') =>
            'AI недоступен в вашем регионе',
          _ =>
            'Сейчас AI временно недоступен. Вы можете продолжить чтение молитв и Библии.',
        });
      }
      return response;
    } on TimeoutException {
      throw GeminiException(
        'Сейчас AI временно недоступен. Вы можете продолжить чтение молитв и Библии.',
      );
    } on GeminiException {
      rethrow;
    } catch (_) {
      throw GeminiException('Нет соединения с интернетом');
    }
  }

  Stream<String> _parseSse(http.StreamedResponse response) async* {
    await for (final line
        in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(const Duration(seconds: 30))) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') continue;
      try {
        final json = jsonDecode(data) as Map<String, dynamic>;
        final parts =
            (json['candidates'] as List?)?.firstOrNull?['content']?['parts']
                as List?;
        for (final p in parts ?? const []) {
          final text = (p as Map)['text'] as String?;
          if (text != null && text.isNotEmpty && p['thought'] != true) {
            yield text;
          }
        }
      } catch (_) {
        // Пропускаем неполные или служебные чанки.
      }
    }
  }
}

final geminiServiceProvider = Provider<GeminiService>((_) => GeminiService());
