import 'dart:async';

import 'package:flutter/foundation.dart';

import 'gemini_service.dart' show GeminiException;

/// Плеер, в который [Narration] подаёт фрагменты.
abstract interface class NarrationOutput {
  /// Начать проигрывание с первого фрагмента (не ждёт его окончания).
  Future<void> start(String path);

  /// Поставить фрагмент в конец очереди.
  Future<void> add(String path);

  /// Продолжить с фрагмента [index], если очередь успела закончиться.
  Future<void> resumeAt(int index);

  int get index;

  /// Очередь проиграна до конца.
  bool get ended;

  /// Сменился фрагмент или состояние.
  Stream<void> get changes;
}

/// Озвучка длинного текста по частям: следующие фрагменты загружаются, пока
/// звучит текущий, поэтому пауз нет. Запас небольшой — за текст, который
/// человек не дослушает, платить не нужно.
class Narration extends ChangeNotifier {
  Narration({
    required this.chunks,
    required this.load,
    required this.output,
    this.retryDelay = const Duration(seconds: 3),
  });

  final List<String> chunks;

  /// Текст фрагмента → путь к готовому файлу.
  final Future<String> Function(String chunk) load;
  final NarrationOutput output;
  final Duration retryDelay;

  /// Сколько фрагментов держать готовыми после текущего.
  static const ahead = 2;

  int _next = 0;
  bool _filling = false;
  bool _disposed = false;
  final _stop = Completer<void>();

  /// Причина остановки загрузки; [fill] продолжает с того же места.
  String? get error => _error;
  String? _error;

  /// Первый фрагмент уже в плеере.
  bool get started => _next > 0;

  /// Загружены ещё не все фрагменты.
  bool get hasMore => _next < chunks.length;

  /// Запустить загрузку или продолжить её после ошибки.
  Future<void> fill() async {
    if (_filling || _disposed) return;
    _filling = true;
    _error = null;
    notifyListeners();
    try {
      while (hasMore) {
        await _waitForRoom();
        if (_disposed) return;
        final path = await _load(chunks[_next]);
        if (_disposed) return;
        if (_next == 0) {
          await output.start(path);
        } else {
          await output.add(path);
          // Сеть не успела, и плеер доиграл всё, что было.
          if (!_disposed && output.ended) await output.resumeAt(_next);
        }
        if (_disposed) return;
        _next++;
        notifyListeners();
      }
    } catch (e) {
      if (_disposed) return;
      _error = e is GeminiException
          ? e.message
          : 'Не удалось воспроизвести аудио. Попробуйте ещё раз.';
    } finally {
      _filling = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool get _hasRoom => output.index >= _next - ahead;

  Future<void> _waitForRoom() async {
    if (_hasRoom) return;
    final ready = Completer<void>();
    // Одна подписка на всё ожидание: поток плеера при каждой новой сразу
    // повторяет последнее событие, и цикл крутился бы вхолостую.
    void check([Object? _]) {
      if (_hasRoom && !ready.isCompleted) ready.complete();
    }

    final sub = output.changes.listen(check, onError: check);
    check();
    await Future.any([ready.future, _stop.future]);
    await sub.cancel();
  }

  Future<String> _load(String chunk) async {
    try {
      return await load(chunk);
    } catch (_) {
      // Пока звучит загруженное, есть время повторить незаметно.
      if (!started) rethrow;
      await Future.any([Future<void>.delayed(retryDelay), _stop.future]);
      if (_disposed) rethrow;
      return load(chunk);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stop.complete();
    super.dispose();
  }
}
