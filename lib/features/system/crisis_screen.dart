import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/app_actions.dart';
import '../../core/crisis.dart';
import '../../core/l10n.dart';
import '../../design/widgets.dart';
import '../../state/app_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// SYS-01 — кризисный экран (раздел 16.3 ТЗ). Работает без сети и без защит
/// (сеть нужна только каталогу линий помощи).
class CrisisScreen extends ConsumerWidget {
  const CrisisScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final contacts = crisisContacts(
      region: ref.watch(sessionProvider.select((s) => s.region)),
      country: View.of(context).platformDispatcher.locale.countryCode,
    );
    return Scaffold(
      appBar: appHeader(context, context.tr('Вы не одни', 'You are not alone')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(
            context.tr(
              'Похоже, вам сейчас очень тяжело. Это важно, и вы заслуживаете поддержки.',
              'It sounds like you are going through a very hard time. This matters, and you deserve support.',
            ),
            style: t.headlineSmall,
          ),
          const SizedBox(height: 12),
          Text(
            context.tr(
              'Пожалуйста, свяжитесь с тем, кто может помочь прямо сейчас: близким человеком, специалистом или священником. '
                  'Если есть непосредственная опасность — позвоните в экстренную службу.',
              'Please reach out to someone who can help right now: a loved one, a professional or a priest. '
                  'If you are in immediate danger, call emergency services.',
            ),
            style: t.bodyLarge,
          ),
          const SizedBox(height: 20),
          for (final contact in contacts) ...[
            AppCard(
              onTap: () => callPhone(context, contact.phone),
              child: Row(
                children: [
                  IconBadge(PhosphorIconsRegular.phone, tint: c.danger),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr(contact.ru, contact.en),
                          style: t.titleMedium,
                        ),
                        Text(
                          contact.phone,
                          style: t.titleLarge?.copyWith(color: c.danger),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          SecondaryButton(
            label: context.tr(
              'Линии помощи в других странах',
              'Find a helpline in your country',
            ),
            onPressed: () => openUri(Uri.parse(crisisDirectoryUrl)),
          ),
          const SizedBox(height: 10),
          SecondaryButton(
            label: context.tr(
              'Написать близкому человеку',
              'Message someone close',
            ),
            onPressed: () => shareText(
              context.tr(
                'Мне сейчас тяжело. Можешь, пожалуйста, написать или позвонить?',
                'I am having a hard time. Could you please text or call me?',
              ),
              subject: context.tr('Мне нужна поддержка', 'I need support'),
            ),
          ),
          const SizedBox(height: 24),
          AppCard(
            color: c.surfaceWarm,
            child: Text(
              context.tr(
                'Господи, будь со мной в этот час. Дай мне сил попросить о помощи и не оставляй меня. Аминь.',
                'Lord, be with me in this hour. Give me strength to ask for help, and do not leave me. Amen.',
              ),
              style: t.bodyLarge?.copyWith(fontStyle: FontStyle.italic),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            context.tr(
              'Если номер не отвечает или вы в другой стране, звоните в местную службу экстренной помощи.',
              'If a number does not work or you are in another country, call your local emergency service.',
            ),
            style: t.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ),
    );
  }
}
