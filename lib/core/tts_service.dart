import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api_proxy.dart';
import 'gemini_service.dart' show GeminiException;

const _voiceId = String.fromEnvironment(
  'ELEVENLABS_VOICE_ID',
  defaultValue: 'OmiN5OoGtndz0F9qqRP1',
);

/// Flash — низкая задержка (~75 ms), подходит для русского.
const _model = String.fromEnvironment(
  'ELEVENLABS_MODEL',
  defaultValue: 'eleven_flash_v2_5',
);

/// Голоса озвучки. Сейчас один основной голос.
enum TtsVoice {
  primary('OmiN5OoGtndz0F9qqRP1', 'Спокойный');

  const TtsVoice(this.apiName, this.title);
  final String apiName;
  final String title;
}

/// Озвучка через облачный TTS. Готовое аудио кэшируется на устройстве.
class TtsService {
  TtsService({
    http.Client? client,
    Future<Directory> Function()? cacheDir,
    Future<String> Function()? idToken,
  }) : _client = client ?? http.Client(),
       _cacheDir = cacheDir ?? getApplicationCacheDirectory,
       _idToken = idToken ?? firebaseIdToken;
  final http.Client _client;
  final Future<Directory> Function() _cacheDir;
  final Future<String> Function() _idToken;
  final _inflight = <String, Future<File>>{};

  /// Лимит на один запрос; длинные тексты режем на куски снаружи.
  static const maxChars = 2200;

  /// Первый кусок маленький, чтобы плеер стартовал быстро.
  static const chunkTarget = 380;

  /// Следующие крупнее: меньше стыков и запросов к прокси.
  static const nextChunkTarget = 1000;

  /// Максимальный размер кэша озвучки на диске (50 МБ).
  static const _maxCacheBytes = 50 * 1024 * 1024;

  /// Разбить текст на куски по предложениям (для прогрессивного воспроизведения).
  static List<String> chunkText(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return const [];
    if (clean.length <= chunkTarget) {
      return [
        clean.length > maxChars ? '${clean.substring(0, maxChars)}…' : clean,
      ];
    }

    final sentences = clean.split(RegExp(r'(?<=[.!?…;:])\s+'));
    final parts = <String>[];
    final buf = StringBuffer();

    void flush() {
      final s = buf.toString().trim();
      if (s.isNotEmpty) parts.add(s);
      buf.clear();
    }

    for (final raw in sentences) {
      final s = raw.trim();
      if (s.isEmpty) continue;
      if (s.length > maxChars) {
        flush();
        for (var i = 0; i < s.length; i += maxChars) {
          final end = (i + maxChars < s.length) ? i + maxChars : s.length;
          parts.add(s.substring(i, end));
        }
        continue;
      }
      if (buf.isEmpty) {
        buf.write(s);
      } else if (buf.length + 1 + s.length <=
          (parts.isEmpty ? chunkTarget : nextChunkTarget)) {
        buf.write(' $s');
      } else {
        flush();
        buf.write(s);
      }
    }
    flush();
    return parts.isEmpty
        ? [clean.substring(0, clean.length.clamp(0, maxChars))]
        : parts;
  }

  Future<File> synthesize(String text, TtsVoice voice) async {
    final clean = text.trim();
    if (clean.isEmpty) throw GeminiException('Нечего озвучивать');
    final input = clean.length > maxChars
        ? '${clean.substring(0, maxChars)}…'
        : clean;

    final voiceId = voice.apiName.isNotEmpty ? voice.apiName : _voiceId;
    final dir = Directory('${(await _cacheDir()).path}/tts');
    await dir.create(recursive: true);
    // v2: прежние версии могли сохранить недокачанный файл как готовый.
    final name = sha1
        .convert(utf8.encode('v2|eleven|$voiceId|$_model|22050|flash|$input'))
        .toString();
    final file = File('${dir.path}/$name.mp3');
    if (await file.exists()) {
      // Свежая дата защищает от очистки кэша файл, который сейчас слушают.
      try {
        await file.setLastModified(DateTime.now());
      } catch (_) {}
      return file;
    }

    final existing = _inflight[name];
    if (existing != null) return existing;

    final future = _fetch(file, input, voiceId);
    _inflight[name] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(name);
    }
  }

  Future<File> _fetch(File file, String input, String voiceId) async {
    if (!useLocalTtsKeys && !hasApiProxy) {
      throw GeminiException('Озвучка временно недоступна');
    }

    final http.Request req;
    if (hasApiProxy) {
      final token = await _idToken();
      req = http.Request('POST', proxyEndpoint('tts'))
        ..headers.addAll({
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          'Accept': 'audio/mpeg',
        })
        ..body = jsonEncode({
          'text': input,
          'voiceId': voiceId,
          'modelId': _model,
        });
    } else if (useLocalTtsKeys) {
      req =
          http.Request(
              'POST',
              Uri.parse(
                'https://api.elevenlabs.io/v1/text-to-speech/$voiceId/stream'
                '?output_format=mp3_22050_32&optimize_streaming_latency=4',
              ),
            )
            ..headers.addAll({
              'Content-Type': 'application/json',
              'xi-api-key': elevenLabsApiKeyLocal,
              'Accept': 'audio/mpeg',
            })
            ..body = jsonEncode({
              'text': input,
              'model_id': _model,
              'voice_settings': {'stability': 0.4, 'similarity_boost': 0.7},
            });
    } else {
      throw GeminiException('Озвучка временно недоступна');
    }

    final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(req).timeout(const Duration(seconds: 45));
    } catch (_) {
      throw GeminiException(
        'Не удалось создать аудио. Проверьте интернет и попробуйте ещё раз.',
      );
    }

    if (streamed.statusCode != 200) {
      final retrySec = int.tryParse(streamed.headers['retry-after'] ?? '');
      throw GeminiException(switch (streamed.statusCode) {
        401 || 403 => 'Войдите в аккаунт, чтобы пользоваться озвучкой',
        429 =>
          retrySec != null && retrySec > 0 && retrySec < 120
              ? 'Слишком много запросов на озвучку. Попробуйте через $retrySec с'
              : 'Слишком много запросов на озвучку. Попробуйте позже',
        _ => 'Не удалось создать аудио. Попробуйте ещё раз.',
      });
    }

    // Под настоящим именем файл появляется, только когда скачан целиком.
    final part = File('${file.path}.part');
    try {
      final sink = part.openWrite();
      try {
        await sink.addStream(
          streamed.stream.timeout(const Duration(seconds: 30)),
        );
      } finally {
        await sink.close();
      }
      if (await part.length() == 0) throw const FormatException('empty audio');
      await part.rename(file.path);
    } catch (_) {
      try {
        await part.delete();
      } catch (_) {}
      throw GeminiException(
        'Не удалось создать аудио. Проверьте интернет и попробуйте ещё раз.',
      );
    }
    unawaited(_pruneCache(file.parent));
    return file;
  }

  Future<void> _pruneCache(Directory dir) async {
    try {
      final entries = <({File file, int size, DateTime modified})>[];
      var total = 0;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        total += stat.size;
        entries.add((file: entity, size: stat.size, modified: stat.modified));
      }
      if (total <= _maxCacheBytes) return;
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final e in entries) {
        if (total <= _maxCacheBytes) break;
        await e.file.delete();
        total -= e.size;
      }
    } catch (_) {}
  }
}

final ttsServiceProvider = Provider<TtsService>((_) => TtsService());
