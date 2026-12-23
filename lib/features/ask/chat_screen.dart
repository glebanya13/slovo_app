import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/ai_gate.dart';
import '../../core/app_actions.dart';
import '../../core/connectivity.dart';
import '../../core/crisis.dart';
import '../../core/gemini_service.dart';
import '../../core/smooth_stream.dart';
import '../../data/mock_data.dart';
import '../../design/listen_sheet.dart';
import '../../design/widgets.dart';
import '../../state/app_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class _Msg {
  _Msg.user(this.text) : fromUser = true, at = DateTime.now();
  _Msg.ai() : fromUser = false, text = '', at = DateTime.now();
  _Msg.fromStored(StoredChatMessage m)
    : fromUser = m.fromUser,
      text = m.text,
      at = m.at,
      failed = m.failed,
      done = true;
  final bool fromUser;
  String text;
  DateTime at;

  bool done = false;
  bool failed = false;
  bool streaming = false;

  StoredChatMessage toStored() =>
      StoredChatMessage(fromUser: fromUser, text: text, at: at, failed: failed);
}

/// AI-02 — чат с сохранением истории на устройстве.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, this.initialQuestion});
  final String? initialQuestion;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _msgs = <_Msg>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<String>? _sub;
  SmoothStreamBuffer? _reveal;
  var _restored = false;
  var _sending = false;

  @override
  void initState() {
    super.initState();
    unawaited(warmSpeechToText());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restore();
      final q = widget.initialQuestion;
      if (q != null && q.isNotEmpty) _send(q);
    });
  }

  void _restore() {
    if (_restored) return;
    _restored = true;
    final private = ref.read(sessionProvider).privateAi;
    if (private) return;
    final stored = ref.read(chatHistoryProvider);
    if (stored.isEmpty) return;
    setState(() {
      _msgs
        ..clear()
        ..addAll([for (final m in stored) _Msg.fromStored(m)]);
    });
    _scrollDown();
  }

  void _persist() {
    final private = ref.read(sessionProvider).privateAi;
    if (private) {
      ref.read(chatHistoryProvider.notifier).clear();
      return;
    }
    final ready = [
      for (final m in _msgs)
        if (m.text.trim().isNotEmpty && (m.done || m.fromUser) && !m.streaming)
          m.toStored(),
    ];
    ref.read(chatHistoryProvider.notifier).saveAll(ready);
  }

  Future<void> _send(String q) async {
    q = q.trim();
    if (q.isEmpty || _sending || _sub != null || _reveal != null) return;
    _sending = true;
    try {
      // Помощь — раньше всего, даже без разрешения на AI. После возврата
      // вопрос не пропадает: на него ответит AI.
      if (soundsLikeCrisis(q)) {
        await context.push('/help-now');
        if (!mounted) return;
      }
      if (!await ensureAiConsent(context, ref)) return;
    } finally {
      _sending = false;
    }
    if (!mounted) return;
    _input.clear();
    final session = ref.read(sessionProvider);
    final tradition = session.tradition;
    final online = ref.read(isOnlineProvider);
    final cached = ref.read(aiCacheProvider.notifier).get(q, tradition);

    if (!online) {
      if (cached != null) {
        setState(
          () => _msgs.addAll([
            _Msg.user(q),
            _Msg.ai()
              ..text = cached.answer
              ..done = true,
          ]),
        );
        _persist();
        _scrollDown();
        return;
      }
      setState(
        () => _msgs.addAll([
          _Msg.user(q),
          _Msg.ai()
            ..failed = true
            ..done = true
            ..text =
                'Нет соединения с интернетом. Вы можете читать Библию и молитвы офлайн; AI снова ответит, когда появится сеть.',
        ]),
      );
      _persist();
      _scrollDown();
      return;
    }

    final history = [
      for (final m in _msgs)
        if (!m.failed && m.text.isNotEmpty)
          ChatTurn(fromUser: m.fromUser, text: m.text),
      ChatTurn(fromUser: true, text: q),
    ];
    final ai = _Msg.ai()..streaming = true;
    setState(() => _msgs.addAll([_Msg.user(q), ai]));
    _persist();

    _reveal = SmoothStreamBuffer(
      onUpdate: () {
        if (!mounted) return;
        setState(() => ai.text = _reveal!.visible);
        _scrollDown(force: false);
      },
      onCaughtUp: () {
        if (!mounted) return;
        setState(() {
          ai.streaming = false;
          ai.done = true;
          _reveal?.dispose();
          _reveal = null;
        });
        if (!ai.failed && ai.text.trim().isNotEmpty) {
          ref
              .read(aiCacheProvider.notifier)
              .put(question: q, answer: ai.text, tradition: tradition);
        }
        _persist();
        _scrollDown(force: false);
      },
    );

    final stream = ref
        .read(geminiServiceProvider)
        .streamReply(
          history: history,
          tradition: tradition,
          language: session.localeCode,
        );
    _sub = stream.listen(
      (chunk) => _reveal?.add(chunk),
      onError: (Object e) {
        _reveal?.dispose();
        _reveal = null;
        if (!mounted) return;
        final offlineFallback = cached;
        setState(() {
          ai.failed = offlineFallback == null;
          ai.done = true;
          ai.streaming = false;
          ai.text = offlineFallback != null
              ? offlineFallback.answer
              : (e is GeminiException
                    ? e.message
                    : 'Сейчас AI временно недоступен. Вы можете продолжить чтение молитв и Библии.');
          _sub = null;
        });
        _persist();
      },
      onDone: () {
        _sub = null;
        _reveal?.markStreamDone();
      },
      cancelOnError: true,
    );
  }

  void _scrollDown({bool force = true}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final pos = _scroll.position;
        if (!force && (pos.maxScrollExtent - pos.pixels) > 120) return;
        _scroll.animateTo(
          pos.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      });

  void _stop() {
    if (_sub == null && _reveal == null) return;
    _sub?.cancel();
    _sub = null;
    final reveal = _reveal;
    _reveal = null;
    final partial = reveal?.visible ?? '';
    reveal?.dispose();
    if (!mounted) return;
    setState(() {
      for (var i = _msgs.length - 1; i >= 0; i--) {
        if (_msgs[i].streaming) {
          _msgs[i].streaming = false;
          _msgs[i].done = true;
          if (partial.isNotEmpty) _msgs[i].text = partial;
          break;
        }
      }
    });
    _persist();
  }

  void _retryFailed(int index) {
    if (_sub != null || _reveal != null) return;
    String? prevQuestion;
    for (var i = index - 1; i >= 0; i--) {
      if (_msgs[i].fromUser && _msgs[i].text.trim().isNotEmpty) {
        prevQuestion = _msgs[i].text;
        break;
      }
    }
    if (prevQuestion == null) return;
    setState(() {
      _msgs.removeAt(index);
      if (index - 1 >= 0 &&
          _msgs[index - 1].fromUser &&
          _msgs[index - 1].text == prevQuestion) {
        _msgs.removeAt(index - 1);
      }
    });
    _persist();
    _send(prevQuestion);
  }

  Future<void> _clearHistory() async {
    final ok = await showBrandConfirm(
      context,
      title: 'Очистить беседу?',
      body: 'История вопросов и ответов будет удалена с этого телефона.',
      action: 'Очистить',
      danger: true,
    );
    if (!ok || !mounted) return;
    _sub?.cancel();
    _reveal?.dispose();
    _reveal = null;
    _sub = null;
    setState(() => _msgs.clear());
    ref.read(chatHistoryProvider.notifier).clear();
    ref.read(aiCacheProvider.notifier).clear();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _reveal?.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final private = ref.watch(sessionProvider).privateAi;
    final online = ref.watch(isOnlineProvider);
    return Scaffold(
      appBar: appHeader(
        context,
        'Беседа',
        actions: [
          if (!online)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: c.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      PhosphorIconsRegular.wifiSlash,
                      size: 16,
                      color: c.danger,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Нет сети',
                      style: context.text.bodySmall?.copyWith(
                        color: c.danger,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_msgs.isNotEmpty && !private)
            IconButton(
              tooltip: 'Очистить беседу',
              onPressed: _clearHistory,
              icon: const Icon(PhosphorIconsRegular.trash, size: 20),
            ),
          if (private)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(PhosphorIconsRegular.lock, color: c.goldStrong),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (private)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  'Приватный режим: эта беседа не сохранится после выхода',
                  style: context.text.bodySmall?.copyWith(color: c.goldStrong),
                  textAlign: TextAlign.center,
                ),
              ),
            Expanded(
              child: _msgs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Задайте вопрос о вере, Писании или молитве',
                          textAlign: TextAlign.center,
                          style: context.text.bodyLarge?.copyWith(
                            color: c.textMuted,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      itemCount: _msgs.length,
                      itemBuilder: (context, i) {
                        final m = _msgs[i];
                        final isLast = i == _msgs.length - 1;
                        return m.fromUser
                            ? _UserBubble(m.text)
                            : _AiBubble(
                                msg: m,
                                isLast: isLast,
                                onFollowUp: _send,
                                onRetry: m.failed
                                    ? () => _retryFailed(i)
                                    : null,
                                onCopy: () => copyText(context, m.text),
                                onReport: () => reportAiAnswer(context, m.text),
                                onSpeak: () => showListenSheet(
                                  context,
                                  ref,
                                  title: 'Ответ помощника',
                                  text: m.text,
                                ),
                                onSave: () {
                                  if (m.text.trim().isEmpty) return;
                                  ref
                                      .read(myPrayersProvider.notifier)
                                      .add(
                                        MyPrayer(
                                          title: 'Ответ AI',
                                          text: m.text.trim(),
                                          aiGenerated: true,
                                        ),
                                      );
                                  showSnack(
                                    context,
                                    'Сохранено в «Мои молитвы»',
                                  );
                                },
                              );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: ChatInput(
                controller: _input,
                isGenerating: _sub != null || _reveal != null,
                onStop: _stop,
                onSend: () => _send(_input.text),
                onMic: () async {
                  if (await dictateInto(context, _input) && mounted) {
                    _send(_input.text);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypingCaret extends StatefulWidget {
  const _TypingCaret({required this.color});
  final Color color;

  @override
  State<_TypingCaret> createState() => _TypingCaretState();
}

class _TypingCaretState extends State<_TypingCaret>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.2, end: 1.0).animate(_c),
    child: Container(
      width: 2,
      height: 16,
      margin: const EdgeInsets.only(left: 2),
      color: widget.color,
    ),
  );
}

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(left: 48, top: 8, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: context.colors.surfaceWarm,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(text, style: context.text.bodyLarge),
    ),
  );
}

class _AiBubble extends StatelessWidget {
  const _AiBubble({
    required this.msg,
    required this.isLast,
    required this.onFollowUp,
    required this.onCopy,
    required this.onSpeak,
    required this.onSave,
    required this.onReport,
    this.onRetry,
  });
  final _Msg msg;
  final bool isLast;
  final ValueChanged<String> onFollowUp;
  final VoidCallback onCopy;
  final VoidCallback onSpeak;
  final VoidCallback onSave;
  final VoidCallback onReport;
  final VoidCallback? onRetry;

  List<(String, String)> _followUpsFor(String text, List<BibleRef> refs) {
    final lower = text.toLowerCase();
    final isPrayer =
        lower.contains('аминь') ||
        (lower.contains('господи') && lower.contains('молитв'));
    if (isPrayer) {
      return const [
        ('Ещё молитвы', 'Предложи ещё 2–3 другие молитвы по этой же теме.'),
        (
          'Цитаты из Библии',
          'Какие места из Священного Писания поддерживают эту молитву? Приведи 2–3 ссылки.',
        ),
        (
          'Объясни смысл',
          'Кратко объясни смысл и духовное значение этой молитвы.',
        ),
      ];
    }
    if (refs.isNotEmpty) {
      return const [
        ('Объясни проще', 'Объясни этот ответ ещё проще, короткими словами.'),
        (
          'По Катехизису',
          'Что об этом говорится в Катехизисе и учении Церкви?',
        ),
        ('Молитва по теме', 'Составь короткую личную молитву по этой теме.'),
      ];
    }
    return const [
      (
        'Цитаты из Библии',
        'Какие цитаты из Библии относятся к этому вопросу? Приведи 2–3 точных места.',
      ),
      ('Объясни проще', 'Объясни это проще и нагляднее.'),
      (
        'По Катехизису',
        'Как это раскрывается в Катехизисе и церковном учении?',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final refs = msg.done && !msg.failed
        ? parseBibleRefs(msg.text)
        : const <BibleRef>[];
    final followUps = msg.done && !msg.failed
        ? _followUpsFor(msg.text, refs)
        : const <(String, String)>[];
    return Container(
      margin: const EdgeInsets.only(right: 8, top: 8, bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AiBadge(label: 'AI-помощник'),
              const Spacer(),
              if (msg.streaming)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.gold,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          AnimatedSize(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            alignment: Alignment.topLeft,
            child: SelectionArea(
              child: Text.rich(
                TextSpan(
                  style: t.bodyLarge?.copyWith(
                    color: msg.failed ? c.textMuted : null,
                    height: 1.45,
                  ),
                  children: [
                    TextSpan(
                      text: msg.text.isEmpty && msg.streaming
                          ? ''
                          : (msg.text.isEmpty ? '…' : msg.text),
                    ),
                    if (msg.streaming)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: _TypingCaret(color: c.goldStrong),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (msg.done && msg.failed && onRetry != null) ...[
            const SizedBox(height: 10),
            SoftChip(
              icon: PhosphorIconsRegular.arrowClockwise,
              label: 'Повторить',
              onTap: onRetry!,
            ),
          ],
          if (msg.done && !msg.failed) ...[
            const SizedBox(height: 10),
            if (refs.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in refs)
                    ActionChip(
                      avatar: Icon(
                        PhosphorIconsRegular.bookOpen,
                        size: 15,
                        color: c.goldStrong,
                      ),
                      label: Text(r.label),
                      labelStyle: t.bodySmall?.copyWith(
                        color: c.goldStrong,
                        fontWeight: FontWeight.w600,
                      ),
                      backgroundColor: c.surfaceWarm,
                      side: BorderSide(color: c.gold.withValues(alpha: 0.35)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final q = r.verse != null ? '?v=${r.verse}' : '';
                        context.push('/read/${r.bookId}/${r.chapter}$q');
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            if (isLast && followUps.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (label, prompt) in followUps)
                    SoftChip(label: label, onTap: () => onFollowUp(prompt)),
                ],
              ),
              const SizedBox(height: 4),
            ],
            Row(
              children: [
                IconButton(
                  tooltip: 'Копировать',
                  onPressed: onCopy,
                  icon: const Icon(PhosphorIconsRegular.copy, size: 19),
                ),
                IconButton(
                  tooltip: 'Озвучить',
                  onPressed: onSpeak,
                  icon: const Icon(PhosphorIconsRegular.speakerHigh, size: 20),
                ),
                IconButton(
                  tooltip: 'Сохранить',
                  onPressed: onSave,
                  icon: const Icon(
                    PhosphorIconsRegular.bookmarkSimple,
                    size: 20,
                  ),
                ),
                IconButton(
                  tooltip: 'Пожаловаться на ответ',
                  onPressed: onReport,
                  icon: const Icon(PhosphorIconsRegular.flag, size: 20),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
