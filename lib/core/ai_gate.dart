import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../app/theme.dart';
import '../state/app_state.dart';
import 'app_actions.dart';
import 'brand.dart';
import 'l10n.dart';

/// Согласие на передачу данных в Gemini и ElevenLabs.
bool hasAiConsent(WidgetRef ref) => ref.read(sessionProvider).aiConsent;

/// Показывает полное раскрытие и запрашивает согласие.
/// Возвращает true, если согласие уже есть или только что получено.
Future<bool> ensureAiConsent(BuildContext context, WidgetRef ref) async {
  if (hasAiConsent(ref)) return true;
  if (!context.mounted) return false;

  final accepted = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheet) {
      final c = sheet.colors;
      final t = sheet.text;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.9,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Icon(
                    PhosphorIconsRegular.sparkle,
                    size: 40,
                    color: c.goldStrong,
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    sheet.tr(
                      'Разрешение на AI и озвучку',
                      'Permission for AI and voiceover',
                    ),
                    style: t.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  sheet.tr(
                    'Чтобы ответить на вопрос, создать молитву или озвучить текст, приложение передаёт данные сторонним сервисам. Без разрешения эти функции недоступны.',
                    'To answer a question, write a prayer or read text aloud, the app sends data to third-party services. These features are unavailable without your permission.',
                  ),
                  style: t.bodyMedium?.copyWith(color: c.textMuted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                _InfoList(
                  title: sheet.tr('Что отправляется', 'What is sent'),
                  style: t.bodyMedium,
                  items: [
                    sheet.tr(
                      'Текст вопроса и предыдущие сообщения текущей беседы.',
                      'Your question and earlier messages in the current conversation.',
                    ),
                    sheet.tr(
                      'Выбранная традиция (сведения о религиозных взглядах), чтобы учесть её в ответе.',
                      'Your selected tradition (information about religious beliefs), so the answer can reflect it.',
                    ),
                    sheet.tr(
                      'Для молитвы — повод и описание, которое вы указали.',
                      'For a prayer: the occasion and the description you entered.',
                    ),
                    sheet.tr(
                      'Для объяснения стиха — ссылка и текст стиха.',
                      'For a verse explanation: the reference and text of the verse.',
                    ),
                    sheet.tr(
                      'Для озвучки — текст, который вы выбрали.',
                      'For voiceover: the text you chose.',
                    ),
                    sheet.tr(
                      'Технические данные запроса: время, версия приложения, IP-адрес.',
                      'Technical request data: time, app version, IP address.',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _InfoList(
                  title: sheet.tr('Кому', 'Who receives it'),
                  style: t.bodyMedium,
                  items: [
                    sheet.tr(
                      'Google LLC (Gemini API) — генерация ответов, молитв и объяснений.',
                      'Google LLC (Gemini API): generates answers, prayers and explanations.',
                    ),
                    sheet.tr(
                      'ElevenLabs — озвучка текста.',
                      'ElevenLabs: reads text aloud.',
                    ),
                    sheet.tr(
                      'Cloudflare Workers — наш прокси для запросов.',
                      'Cloudflare Workers: our request proxy.',
                    ),
                    sheet.tr(
                      'Firebase (Google) — вход, синхронизация, push и диагностика.',
                      'Firebase (Google): sign-in, sync, push and diagnostics.',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _InfoList(
                  title: sheet.tr('Важно', 'Important'),
                  style: t.bodyMedium,
                  items: [
                    sheet.tr(
                      'Мы не добавляем имя, email и контакты в AI-запросы, но если вы сами напишете их, они уйдут провайдеру.',
                      'We do not add your name, email or contacts to AI requests, but if you type them yourself, they are sent to the provider.',
                    ),
                    sheet.tr(
                      'Не вводите медицинские и другие чувствительные данные, если не хотите их передавать.',
                      'Do not enter medical or other sensitive data unless you want to share it.',
                    ),
                    sheet.tr(
                      'Google и ElevenLabs обрабатывают запросы по своим условиям; сроки хранения и удаление описаны в политике.',
                      'Google and ElevenLabs process requests under their own terms; retention and deletion are described in the policy.',
                    ),
                    sheet.tr(
                      'Ответы AI могут содержать ошибки.',
                      'AI answers may contain mistakes.',
                    ),
                    sheet.tr(
                      'Отозвать разрешение можно в Настройках → Конфиденциальность.',
                      'You can withdraw permission in Settings → Privacy.',
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheet, true),
                    child: Text(sheet.tr('Разрешить', 'Allow')),
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: TextButton(
                    onPressed: () => Navigator.pop(sheet, false),
                    child: Text(sheet.tr('Не сейчас', 'Not now')),
                  ),
                ),
                Center(
                  child: TextButton(
                    onPressed: () => openUri(Uri.parse(AppBrand.privacyUrl)),
                    child: Text(
                      sheet.tr('Политика конфиденциальности', 'Privacy Policy'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  if (accepted == true) {
    ref
        .read(sessionProvider.notifier)
        .update((s) => s.copyWith(aiConsent: true));
    return true;
  }
  if (context.mounted) {
    showSnack(
      context,
      context.tr(
        'AI и озвучка выключены. Включить можно в настройках.',
        'AI and voiceover are off. You can turn them on in Settings.',
      ),
    );
  }
  return false;
}

class _InfoList extends StatelessWidget {
  const _InfoList({
    required this.title,
    required this.items,
    required this.style,
  });

  final String title;
  final List<String> items;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.text.titleMedium),
        const SizedBox(height: 6),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('•', style: style?.copyWith(color: c.goldStrong)),
                const SizedBox(width: 8),
                Expanded(child: Text(item, style: style)),
              ],
            ),
          ),
      ],
    );
  }
}
