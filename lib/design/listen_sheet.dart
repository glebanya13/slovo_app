import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../app/theme.dart';
import '../core/ai_gate.dart';
import '../core/narration.dart';
import '../core/tts_service.dart';
import '../state/app_state.dart';
import 'widgets.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Озвучить текст: шторка с плеером.
Future<void> showListenSheet(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String text,
  VoidCallback? onAskAi,
}) async {
  if (!await ensureAiConsent(context, ref)) return;
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    // Иначе на широких экранах Material сжимает шторку в «квадрат» по центру.
    constraints: const BoxConstraints(maxWidth: double.infinity),
    builder: (_) => _ListenSheet(title: title, text: text, onAskAi: onAskAi),
  );
}

class _PlayerOutput implements NarrationOutput {
  _PlayerOutput(this._player);
  final AudioPlayer _player;

  @override
  Future<void> start(String path) async {
    await _player.setAudioSources([AudioSource.file(path)]);
    // play() завершается только с концом воспроизведения — ждать его нельзя.
    unawaited(_player.play().catchError((Object _) {}));
  }

  @override
  Future<void> add(String path) =>
      _player.addAudioSource(AudioSource.file(path));

  @override
  Future<void> resumeAt(int index) => _player.seek(Duration.zero, index: index);

  @override
  int get index => _player.currentIndex ?? 0;

  @override
  bool get ended => _player.processingState == ProcessingState.completed;

  @override
  Stream<void> get changes => _player.playbackEventStream;
}

class _ListenSheet extends ConsumerStatefulWidget {
  const _ListenSheet({required this.title, required this.text, this.onAskAi});
  final String title;
  final String text;
  final VoidCallback? onAskAi;

  @override
  ConsumerState<_ListenSheet> createState() => _ListenSheetState();
}

class _ListenSheetState extends ConsumerState<_ListenSheet> {
  final _player = AudioPlayer();
  late final Narration _narration;
  double _speed = 1;
  int _elapsedSec = 0;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    final voice =
        TtsVoice.values.asNameMap()[ref.read(sessionProvider).voice] ??
        TtsVoice.primary;
    final tts = ref.read(ttsServiceProvider);
    _narration = Narration(
      chunks: TtsService.chunkText(widget.text),
      load: (chunk) async => (await tts.synthesize(chunk, voice)).path,
      output: _PlayerOutput(_player),
    )..addListener(_onNarration);
    if (_narration.chunks.isNotEmpty) _load();
  }

  void _onNarration() {
    if (_narration.started || _narration.error != null) _tick?.cancel();
    if (mounted) setState(() {});
  }

  void _load() {
    _tick?.cancel();
    _elapsedSec = 0;
    if (!_narration.started) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _elapsedSec++);
      });
    }
    // Первое уведомление приходит сразу, а setState в initState запрещён.
    scheduleMicrotask(() {
      if (mounted) unawaited(_narration.fill());
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _narration.dispose();
    _player.dispose();
    super.dispose();
  }

  String _fmt(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _seekBy(Duration delta) async {
    final pos = _player.position + delta;
    final total = _player.duration ?? Duration.zero;
    if (pos < Duration.zero) {
      final idx = _player.currentIndex ?? 0;
      if (idx > 0) {
        await _player.seek(Duration.zero, index: idx - 1);
      } else {
        await _player.seek(Duration.zero);
      }
      return;
    }
    if (total > Duration.zero && pos > total) {
      final idx = _player.currentIndex ?? 0;
      final count = _player.audioSources.length;
      if (idx + 1 < count) {
        await _player.seek(Duration.zero, index: idx + 1);
      } else {
        await _player.seek(total);
      }
      return;
    }
    await _player.seek(pos);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final long = widget.text.trim().length > 800;
    final error = _narration.chunks.isEmpty
        ? 'Нечего озвучивать'
        : _narration.error;
    final started = _narration.started;
    final hasMore = _narration.hasMore;
    return SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: t.titleLarge,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                'Озвучка',
                style: t.bodySmall?.copyWith(color: c.textMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              if (error != null && !started) ...[
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(color: c.textMuted),
                ),
                const SizedBox(height: 12),
                if (_narration.chunks.isNotEmpty)
                  TextButton(
                    onPressed: _load,
                    child: const Text('Попробовать ещё раз'),
                  ),
              ] else if (!started) ...[
                Center(child: CircularProgressIndicator(color: c.gold)),
                const SizedBox(height: 14),
                Text(
                  _elapsedSec < 2
                      ? 'Готовим аудио…'
                      : 'Готовим аудио… $_elapsedSec с',
                  style: t.bodyMedium?.copyWith(color: c.textMuted),
                  textAlign: TextAlign.center,
                ),
                if (long) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Начинаем с первой фразы, остальное догрузится само.',
                    textAlign: TextAlign.center,
                    style: t.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
                const SizedBox(height: 8),
              ] else ...[
                StreamBuilder<Duration>(
                  stream: _player.positionStream,
                  builder: (context, snap) {
                    final pos = snap.data ?? Duration.zero;
                    final total = _player.duration ?? Duration.zero;
                    final max = total.inMilliseconds
                        .toDouble()
                        .clamp(1, double.infinity)
                        .toDouble();
                    return Column(
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: c.gold,
                            inactiveTrackColor: c.chip,
                            thumbColor: c.goldStrong,
                            overlayColor: c.gold.withValues(alpha: 0.15),
                            trackHeight: 3,
                          ),
                          child: Slider(
                            value: pos.inMilliseconds.toDouble().clamp(0, max),
                            max: max,
                            onChanged: (v) =>
                                _player.seek(Duration(milliseconds: v.round())),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _fmt(pos),
                              style: t.bodySmall?.copyWith(color: c.textMuted),
                            ),
                            Text(
                              hasMore ? '${_fmt(total)} · ещё…' : _fmt(total),
                              style: t.bodySmall?.copyWith(color: c.textMuted),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Назад на 10 секунд',
                      onPressed: () => _seekBy(const Duration(seconds: -10)),
                      icon: const Icon(PhosphorIconsRegular.skipBack, size: 30),
                    ),
                    const SizedBox(width: 16),
                    StreamBuilder<PlayerState>(
                      stream: _player.playerStateStream,
                      builder: (context, snap) {
                        final state = snap.data;
                        // Конец очереди, пока не всё загружено, — это ожидание
                        // следующего фрагмента, а не конец текста.
                        final done =
                            state?.processingState ==
                                ProcessingState.completed &&
                            (!hasMore || error != null);
                        final playing = (state?.playing ?? false) && !done;
                        return GestureDetector(
                          onTap: () async {
                            if (done && hasMore) {
                              _load(); // продолжит с непрочитанного места
                              return;
                            }
                            if (done) {
                              await _player.seek(Duration.zero, index: 0);
                            }
                            playing
                                ? await _player.pause()
                                : await _player.play();
                          },
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: c.goldGradient,
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                            ),
                            child: Icon(
                              playing
                                  ? PhosphorIconsRegular.pause
                                  : PhosphorIconsRegular.play,
                              color: c.onGold,
                              size: 36,
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 16),
                    IconButton(
                      tooltip: 'Вперёд на 10 секунд',
                      onPressed: () => _seekBy(const Duration(seconds: 10)),
                      icon: const Icon(
                        PhosphorIconsRegular.skipForward,
                        size: 30,
                      ),
                    ),
                  ],
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Продолжение не загрузилось. $error',
                    textAlign: TextAlign.center,
                    style: t.bodySmall?.copyWith(color: c.textMuted),
                  ),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Загрузить продолжение'),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    for (final s in const [0.75, 1.0, 1.25, 1.5])
                      SoftChip(
                        label: '$s×',
                        selected: _speed == s,
                        onTap: () {
                          setState(() => _speed = s);
                          _player.setSpeed(s);
                        },
                      ),
                  ],
                ),
                if (widget.onAskAi != null) ...[
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onAskAi!();
                    },
                    icon: Icon(
                      PhosphorIconsRegular.sparkle,
                      size: 18,
                      color: c.goldStrong,
                    ),
                    label: Text(
                      'Обсудить с AI',
                      style: TextStyle(color: c.goldStrong),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
