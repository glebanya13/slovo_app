import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/ai_gate.dart';
import '../../core/app_actions.dart';
import '../../core/crisis.dart';
import '../../core/gemini_service.dart';
import '../../core/smooth_stream.dart';
import '../../design/listen_sheet.dart';
import '../../design/widgets.dart';
import '../../state/app_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// PR-05 — создание молитвы с AI.
class CreatePrayerScreen extends ConsumerStatefulWidget {
  const CreatePrayerScreen({super.key});

  @override
  ConsumerState<CreatePrayerScreen> createState() => _CreatePrayerScreenState();
}

class _CreatePrayerScreenState extends ConsumerState<CreatePrayerScreen> {
  static const _occasions = [
    'За здоровье',
    'За семью',
    'За ребёнка',
    'За родителей',
    'О прощении',
    'О защите',
    'Благодарность',
    'Перед важным событием',
    'В трудный момент',
    'Об умершем',
    'О мире',
  ];

  static const _fallbackPrayers = <String, String>{
    'За семью':
        'Господи Боже наш, храни семью нашу в мире, согласии и взаимной любви. '
        'Даруй нам терпение, кротость и мудрость поддерживать друг друга во всякий день. '
        'Огради наш дом от всякого зла и будь защитником нашим. Аминь.',
    'За здоровье':
        'Владыко Вседержителю, Врачу душ и телес наших, призри на немощь нашу и исцели от всякой болезни. '
        'Укрепи силы телесные и душевные, подай бодрость и терпение перенести испытание с упованием на Твою милость. Аминь.',
    'За ребёнка':
        'Господи Иисусе Христе, благослови и сохрани чадо моё. '
        'Наставь на путь истины, огради от соблазнов мира сего и пошли ангела-хранителя на всех путях жизни. Аминь.',
    'За родителей':
        'Милосердный Господи, благослови родителей моих, даровавших мне жизнь и воспитавших меня. '
        'Укрепи их здоровье, даруй им душевный мир, утешение и долгие лета во славу Твою. Аминь.',
    'О прощении':
        'Господи, прости мне согрешения мои вольные и невольные, ведомые и неведомые. '
        'Очисти сердце моё от всякой скверны, зависти и злобы, и научи меня искренне прощать ближних моих, как и Ты прощаешь меня. Аминь.',
    'О защите':
        'Господь — упование моё и прибежище моё, Бог мой, на Которого я уповаю. '
        'Огради меня благодатью Твоей от всякого зла, страха и козней вражиих. Да пребудет мир Твой в сердце моём. Аминь.',
    'Благодарность':
        'Благодарю Тебя, Господи, от всего сердца за милость Твою, за каждый прожитый день, за радости и испытания. '
        'Слава Тебе за Твою неизменную любовь и заботу о нас. Аминь.',
    'Перед важным событием':
        'Господи, благослови дело, к которому я приступаю. '
        'Даруй мне ясность ума, спокойствие и мудрость, чтобы труды мои послужили ко благу и во славу имени Твоего. Аминь.',
    'В трудный момент':
        'Господи, в скорби и смущении сердца прибегаю к Тебе. '
        'Будь опорой моей в этот тяжёлый час, укрепи веру мою и не остави меня без Твоего утешения и помощи. Аминь.',
    'Об умершем':
        'Упокой, Господи, душу усопшего раба Твоего, прости вся согрешения его вольная и невольная и даруй ему Царствие Небесное и вечный покой. Аминь.',
    'О мире':
        'Господи, Царю мира, умири враждующих, исцели раны и ниспошли благодатный мир сердцам нашим и всей земле. Аминь.',
  };

  final _about = TextEditingController();
  String _occasion = 'За семью';
  int _length = 0;
  bool _loading = false;
  bool _usedFallback = false;
  String? _result;
  SmoothStreamBuffer? _reveal;
  StreamSubscription<String>? _sub;

  @override
  void dispose() {
    _sub?.cancel();
    _reveal?.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (soundsLikeCrisis(_about.text)) {
      await context.push('/help-now');
      if (!mounted) return;
    }
    if (!await ensureAiConsent(context, ref)) return;
    if (!mounted) return;
    _sub?.cancel();
    _reveal?.dispose();
    setState(() {
      _loading = true;
      _usedFallback = false;
      _result = '';
    });
    final about = _about.text.trim();
    final length = const [
      'короткую (3–4 предложения)',
      'среднюю (6–8 предложений)',
      'длинную (10–14 предложений)',
    ][_length];
    final prompt =
        'Составь $length личную молитву. Повод: «$_occasion». '
        '${about.isEmpty ? '' : 'О ком или о чём: «$about». '}'
        'Пиши от первого лица, в стиле молитв моей традиции, обращаясь к Богу, закончи словом «Аминь». '
        'Не добавляй фактов и чувств, которых я не называл, и не обещай результата. '
        'Выведи только текст молитвы, без заголовка и пояснений.';

    _reveal = SmoothStreamBuffer(
      onUpdate: () {
        if (!mounted) return;
        setState(() => _result = _reveal!.visible);
      },
      onCaughtUp: () {
        if (!mounted) return;
        setState(() => _loading = false);
      },
    );

    try {
      _sub = ref
          .read(geminiServiceProvider)
          .streamReply(
            history: [ChatTurn(fromUser: true, text: prompt)],
            tradition: ref.read(sessionProvider).tradition,
          )
          .listen(
            (chunk) => _reveal?.add(chunk),
            onError: (Object e) {
              _reveal?.dispose();
              _reveal = null;
              if (!mounted) return;
              final fallback = _fallbackPrayers[_occasion];
              setState(() {
                _result = fallback;
                _usedFallback = true;
                _loading = false;
              });
            },
            onDone: () => _reveal?.markStreamDone(),
            cancelOnError: true,
          );
    } catch (_) {
      if (!mounted) return;
      final fallback = _fallbackPrayers[_occasion];
      setState(() {
        _result = fallback;
        _usedFallback = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return Scaffold(
      appBar: appHeader(context, 'Создать молитву'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text('Повод', style: t.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in _occasions)
                SoftChip(
                  label: o,
                  selected: o == _occasion,
                  onTap: () => setState(() => _occasion = o),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text('О ком или о чём молитва', style: t.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _about,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Например: о сыне, у него экзамен',
              suffixIcon: IconButton(
                tooltip: 'Сказать голосом',
                onPressed: () => dictateInto(context, _about),
                icon: Icon(
                  PhosphorIconsRegular.microphone,
                  color: c.goldStrong,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text('Длина', style: t.titleMedium),
          const SizedBox(height: 8),
          SegmentedTabs(
            labels: const ['Короткая', 'Средняя', 'Длинная'],
            index: _length,
            onChanged: (i) => setState(() => _length = i),
          ),
          const SizedBox(height: 22),
          PrimaryButton(
            label: _loading ? 'Составляю…' : 'Создать',
            icon: PhosphorIconsRegular.sparkle,
            onPressed: _loading ? null : _generate,
          ),
          if (_result != null) ...[
            const SizedBox(height: 22),
            AppCard(
              color: c.aiTint,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(_occasion, style: t.titleMedium)),
                      if (!_usedFallback)
                        const AiBadge(label: 'составлено с AI'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _result!,
                    style: t.bodyLarge?.copyWith(
                      fontFamily: t.titleLarge?.fontFamily,
                      height: 1.55,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: 'Изменить',
                    onPressed: _loading ? null : _generate,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SecondaryButton(
                    label: 'Озвучить',
                    onPressed: _loading
                        ? null
                        : () => showListenSheet(
                            context,
                            ref,
                            title: _occasion,
                            text: _result!,
                          ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            PrimaryButton(
              label: 'Сохранить в мои молитвы',
              onPressed: _loading
                  ? null
                  : () {
                      ref
                          .read(myPrayersProvider.notifier)
                          .add(
                            MyPrayer(
                              title: _occasion,
                              text: _result!,
                              aiGenerated: true,
                            ),
                          );
                      context.pop();
                    },
            ),
            if (!_usedFallback)
              TextButton(
                onPressed: _loading
                    ? null
                    : () => reportAiAnswer(context, _result!),
                child: const Text('Пожаловаться на ответ AI'),
              ),
          ],
        ],
      ),
    );
  }
}
