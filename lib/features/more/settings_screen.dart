import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/theme.dart';
import '../../core/account.dart';
import '../../core/ai_gate.dart';
import '../../core/app_actions.dart';
import '../../core/auth_service.dart';
import '../../core/biometric_service.dart';
import '../../core/brand.dart';
import '../../core/l10n.dart';
import '../../core/local_reminders.dart';
import '../../core/tts_service.dart';
import '../../design/listen_sheet.dart';
import '../../design/widgets.dart';
import '../../state/app_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// SET-01 — настройки.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final s = ref.watch(sessionProvider);
    final n = ref.read(sessionProvider.notifier);

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 22, 0, 8),
      child: Text(
        text,
        style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    );

    final isEn = context.isEn;
    final lang = AppLanguage.fromCode(s.localeCode);

    return Scaffold(
      appBar: appHeader(context, context.tr('Настройки', 'Settings')),
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 28),
        children: [
          header(context.tr('Основные', 'General')),
          FlatSection(
            children: [
              SettingsTile(
                icon: PhosphorIconsRegular.sunDim,
                title: context.tr('Тема оформления', 'Appearance'),
                value: _themeLabel(s.themeMode, isEn: isEn),
                onTap: () => _pickTheme(context, ref),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.translate,
                title: context.tr('Язык', 'Language'),
                value: lang.label,
                onTap: () => _pickLanguage(context, ref),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.church,
                title: context.tr('Традиция', 'Tradition'),
                value: _short(s.tradition, isEn: isEn),
                onTap: () => _pickTradition(context, ref),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.bell,
                title: context.tr('Уведомления', 'Notifications'),
                value: s.pushEnabled
                    ? context.tr('Вкл.', 'On')
                    : context.tr('Выкл.', 'Off'),
                onTap: () => _pickNotifications(context, ref),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.userSound,
                title: context.tr('Голос озвучки', 'Voice'),
                value:
                    (TtsVoice.values.asNameMap()[s.voice] ?? TtsVoice.primary)
                        .title,
                onTap: () => _pickVoice(context, ref),
              ),
            ],
          ),
          header(context.tr('Конфиденциальность', 'Privacy')),
          FlatSection(
            children: [
              SettingsTile(
                icon: PhosphorIconsRegular.lock,
                title: context.tr('Приватный AI', 'Private AI'),
                subtitle: context.tr(
                  'Беседы не сохраняются',
                  'Conversations are not saved',
                ),
                trailing: BrandToggle(
                  value: s.privateAi,
                  onChanged: n.setPrivateAi,
                ),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.church,
                title: context.tr('Хранить традицию', 'Store my tradition'),
                subtitle: context.tr(
                  'Сведения о религиозных взглядах: в аккаунте и для тематических уведомлений. Без согласия — только на этом телефоне.',
                  'Religious-belief data: in your account and for topic notifications. Without consent it stays on this phone.',
                ),
                trailing: BrandToggle(
                  value: s.traditionConsent,
                  onChanged: (v) {
                    n.update((x) => x.copyWith(traditionConsent: v));
                    final updated = ref.read(sessionProvider);
                    // Отписка от темы нужна и при выключенных уведомлениях.
                    if (!v || updated.pushEnabled) {
                      ref.read(pushServiceProvider).syncTopics(updated);
                    }
                  },
                ),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.sparkle,
                title: context.tr('AI и озвучка', 'AI & voice'),
                subtitle: context.tr(
                  'Google Gemini и ElevenLabs. Подробнее при включении.',
                  'Google Gemini and ElevenLabs. Details when enabled.',
                ),
                trailing: BrandToggle(
                  value: s.aiConsent,
                  onChanged: (v) async {
                    if (!v) {
                      n.update((x) => x.copyWith(aiConsent: false));
                      return;
                    }
                    await ensureAiConsent(context, ref);
                  },
                ),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.fingerprint,
                title: context.tr('Face ID и отпечаток', 'Face ID & Touch ID'),
                subtitle: s.appLock
                    ? context.tr('Включено', 'On')
                    : context.tr('Выключено', 'Off'),
                trailing: BrandToggle(
                  value: s.appLock,
                  onChanged: (v) => _toggleAppLock(context, ref, v),
                ),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.eyeSlash,
                title: context.tr(
                  'Скрывать текст уведомлений',
                  'Hide notification text',
                ),
                trailing: BrandToggle(
                  value: s.hideNotificationBody,
                  onChanged: (v) =>
                      n.update((x) => x.copyWith(hideNotificationBody: v)),
                ),
              ),
            ],
          ),
          header(context.tr('Аккаунт', 'Account')),
          FlatSection(
            children: [
              SettingsTile(
                icon: PhosphorIconsRegular.downloadSimple,
                title: context.tr('Экспорт моих данных', 'Export my data'),
                onTap: () => exportUserData(context, ref),
              ),
              if (!s.isGuest)
                SettingsTile(
                  icon: PhosphorIconsRegular.signOut,
                  title: context.tr('Выйти', 'Sign out'),
                  onTap: () => _signOut(context, ref),
                ),
              SettingsTile(
                icon: PhosphorIconsRegular.trash,
                iconColor: c.danger,
                title: s.isGuest
                    ? context.tr('Удалить мои данные', 'Delete my data')
                    : context.tr('Удалить аккаунт', 'Delete account'),
                onTap: () => _deleteAccount(context, ref),
              ),
            ],
          ),
          header(context.tr('Приложение', 'App')),
          FlatSection(
            children: [
              SettingsTile(
                icon: PhosphorIconsRegular.star,
                title: context.tr('Оценить приложение', 'Rate the app'),
                onTap: () => openStoreListing(context, review: true),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.shareNetwork,
                title: context.tr(
                  'Поделиться с друзьями',
                  'Share with friends',
                ),
                onTap: () => shareText(
                  appShareMessage(isEn: isEn),
                  subject: isEn ? AppBrand.nameLatin : AppBrand.name,
                  context: context,
                ),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.chatTeardropText,
                title: context.tr('Обратная связь', 'Feedback'),
                onTap: () => sendEmail(
                  context,
                  to: AppBrand.supportEmail,
                  subject: isEn
                      ? '${AppBrand.nameLatin}: feedback'
                      : '${AppBrand.name}: обратная связь',
                ),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.info,
                title: context.tr('О приложении', 'About'),
                onTap: () => context.push('/more/about'),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.lock,
                title: context.tr('Конфиденциальность', 'Privacy Policy'),
                onTap: () => context.push('/legal/privacy'),
              ),
              SettingsTile(
                icon: PhosphorIconsRegular.fileText,
                title: context.tr('Условия использования', 'Terms of Use'),
                onTap: () => context.push('/legal/terms'),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  context.tr('Делай мир светлее!', 'Make the world brighter!'),
                  style: scriptStyle(size: 30, color: c.goldStrong),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Icon(PhosphorIconsRegular.heart, color: c.gold, size: 20),
            ],
          ),
          const SizedBox(height: 6),
          Center(
            child: FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (_, snap) => Text(
                context.tr(
                  'Версия ${snap.data?.version ?? '…'}',
                  'Version ${snap.data?.version ?? '…'}',
                ),
                style: t.bodySmall?.copyWith(color: c.textMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _themeLabel(String mode, {required bool isEn}) =>
      switch (mode) {
        'dark' => isEn ? 'Dark' : 'Тёмная',
        'system' => isEn ? 'System' : 'Как в системе',
        _ => isEn ? 'Light' : 'Светлая',
      };

  void _pickLanguage(
    BuildContext context,
    WidgetRef ref,
  ) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.page,
          AppSpace.sm,
          AppSpace.page,
          AppSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FlatSection(
              children: [
                for (final lang in AppLanguage.values)
                  SettingsTile(
                    icon: PhosphorIconsRegular.translate,
                    title: lang.label,
                    trailing: ref.read(sessionProvider).localeCode == lang.code
                        ? Icon(
                            PhosphorIconsRegular.check,
                            color: sheet.colors.goldStrong,
                          )
                        : const SizedBox.shrink(),
                    onTap: () {
                      ref
                          .read(sessionProvider.notifier)
                          .update((s) => s.copyWith(localeCode: lang.code));
                      Navigator.pop(sheet);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              sheet.tr(
                'Текст Синодальной Библии и молитвослова пока доступен на русском языке.',
                'The bundled Synodal Bible and prayer book are currently in Russian.',
              ),
              textAlign: TextAlign.center,
              style: sheet.text.bodySmall?.copyWith(
                color: sheet.colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _toggleAppLock(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    final bio = ref.read(biometricServiceProvider);
    if (enable) {
      if (!await bio.isAvailable) {
        if (context.mounted) {
          showSnack(context, 'Биометрия недоступна на этом устройстве');
        }
        return;
      }
      final ok = await bio.authenticate(
        reason: 'Подтвердите, чтобы включить защиту приложения',
      );
      if (!context.mounted) return;
      if (!ok) {
        showSnack(context, 'Не удалось подтвердить биометрию');
        return;
      }
      ref
          .read(sessionProvider.notifier)
          .update((s) => s.copyWith(appLock: true));
      ref.read(appUnlockedProvider.notifier).unlock();
      showSnack(context, 'Защита включена');
    } else {
      final ok = await bio.authenticate(
        reason: 'Подтвердите, чтобы выключить защиту',
      );
      if (!context.mounted) return;
      if (!ok) {
        showSnack(context, 'Не удалось подтвердить биометрию');
        return;
      }
      ref
          .read(sessionProvider.notifier)
          .update((s) => s.copyWith(appLock: false));
      ref.read(appUnlockedProvider.notifier).unlock();
      showSnack(context, 'Защита выключена');
    }
  }

  void _pickTheme(BuildContext context, WidgetRef ref) =>
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: context.colors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.page,
              AppSpace.sm,
              AppSpace.page,
              AppSpace.lg,
            ),
            child: FlatSection(
              children: [
                for (final (id, title) in [
                  ('light', sheet.tr('Светлая', 'Light')),
                  ('dark', sheet.tr('Тёмная', 'Dark')),
                  ('system', sheet.tr('Как в системе', 'System')),
                ])
                  ListTile(
                    title: Text(title, style: sheet.text.bodyLarge),
                    trailing: ref.read(sessionProvider).themeMode == id
                        ? Icon(
                            PhosphorIconsRegular.check,
                            color: sheet.colors.goldStrong,
                          )
                        : null,
                    onTap: () {
                      ref
                          .read(sessionProvider.notifier)
                          .update((s) => s.copyWith(themeMode: id));
                      Navigator.pop(sheet);
                    },
                  ),
              ],
            ),
          ),
        ),
      );

  void _pickNotifications(
    BuildContext context,
    WidgetRef ref,
  ) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: (sheet) {
      return SafeArea(
        child: Consumer(
          builder: (context, ref, _) {
            final s = ref.watch(sessionProvider);
            final n = ref.read(sessionProvider.notifier);
            final morning = TimeOfDay(
              hour: s.morningHour,
              minute: s.morningMinute,
            );
            final evening = TimeOfDay(
              hour: s.eveningHour,
              minute: s.eveningMinute,
            );

            Future<void> reschedule() => rescheduleReminders(
              session: ref.read(sessionProvider),
              reminders: ref.read(localReminderProvider),
              push: ref.read(pushServiceProvider),
            );

            return Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.page,
                AppSpace.sm,
                AppSpace.page,
                AppSpace.lg,
              ),
              child: FlatSection(
                children: [
                  SettingsTile(
                    icon: PhosphorIconsRegular.bell,
                    title: 'Уведомления',
                    subtitle: 'Напоминания утром и вечером',
                    trailing: BrandToggle(
                      value: s.pushEnabled,
                      onChanged: (v) async {
                        n.update((x) => x.copyWith(pushEnabled: v));
                        await reschedule();
                      },
                    ),
                  ),
                  SettingsTile(
                    icon: PhosphorIconsRegular.sun,
                    title: 'Утром',
                    subtitle: morning.format(context),
                    trailing: BrandToggle(
                      value: s.morningReminder,
                      onChanged: s.pushEnabled
                          ? (v) async {
                              n.update((x) => x.copyWith(morningReminder: v));
                              await reschedule();
                            }
                          : null,
                    ),
                    onTap: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: morning,
                      );
                      if (t != null) {
                        n.update(
                          (x) => x.copyWith(
                            morningHour: t.hour,
                            morningMinute: t.minute,
                          ),
                        );
                        await reschedule();
                      }
                    },
                  ),
                  SettingsTile(
                    icon: PhosphorIconsRegular.moon,
                    title: 'Вечером',
                    subtitle: evening.format(context),
                    trailing: BrandToggle(
                      value: s.eveningReminder,
                      onChanged: s.pushEnabled
                          ? (v) async {
                              n.update((x) => x.copyWith(eveningReminder: v));
                              await reschedule();
                            }
                          : null,
                    ),
                    onTap: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: evening,
                      );
                      if (t != null) {
                        n.update(
                          (x) => x.copyWith(
                            eveningHour: t.hour,
                            eveningMinute: t.minute,
                          ),
                        );
                        await reschedule();
                      }
                    },
                  ),
                  SettingsTile(
                    icon: PhosphorIconsRegular.listBullets,
                    title: 'Открыть список уведомлений',
                    onTap: () {
                      Navigator.pop(sheet);
                      context.push('/notifications');
                    },
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );

  static String _short(Tradition t, {bool isEn = false}) => switch (t) {
    Tradition.orthodox => isEn ? 'Orthodox' : 'Православие',
    Tradition.catholic => isEn ? 'Catholic' : 'Католицизм',
    Tradition.protestant => isEn ? 'Protestant' : 'Протестантизм',
    Tradition.exploring => isEn ? 'Exploring' : 'Изучаю',
    Tradition.undecided => isEn ? 'Not selected' : 'Не выбрана',
  };

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    if (!await showBrandConfirm(
      context,
      title: 'Выйти?',
      body:
          'Данные удалятся с этого телефона. Дневник и молитвы вернутся после входа, а список к исповеди и беседы с AI — нет: они хранятся только здесь.',
      action: 'Выйти',
      danger: true,
    )) {
      return;
    }
    final account = ref.read(accountProvider);
    if (!await account.saveBeforeSignOut()) {
      if (!context.mounted) return;
      if (!await showBrandConfirm(
        context,
        title: 'Не всё сохранено',
        body:
            'Последние записи ещё не отправлены в аккаунт. Если выйти сейчас, они пропадут. Подключитесь к интернету и попробуйте снова.',
        action: 'Всё равно выйти',
        danger: true,
      )) {
        return;
      }
    }
    await account.signOut();
    if (context.mounted) context.go('/');
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final guest = ref.read(sessionProvider).isGuest;
    if (!await showBrandConfirm(
      context,
      title: guest ? 'Удалить мои данные?' : 'Удалить аккаунт?',
      body: guest
          ? 'Все записи, молитвы и настройки будут удалены с этого телефона без возможности восстановления.'
          : 'Аккаунт и все данные будут удалены без возможности восстановления. Возможно, потребуется ещё раз подтвердить вход.',
      action: 'Удалить',
      danger: true,
    )) {
      return;
    }
    try {
      await ref
          .read(accountProvider)
          .deleteAccount(promptPassword: () => _askPassword(context));
      if (context.mounted) context.go('/');
    } on AuthCancelled {
      // Пользователь отменил подтверждение входа.
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Не удалось удалить аккаунт: ${authErrorText(e)}'),
          ),
        );
      }
    }
  }

  Future<String?> _askPassword(BuildContext context) async {
    if (!context.mounted) return null;
    return showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _PasswordConfirmSheet(),
    );
  }

  void _pickVoice(
    BuildContext context,
    WidgetRef ref,
  ) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: (sheet) => Consumer(
      builder: (sheetContext, sheetRef, _) {
        final currentVoice = sheetRef.watch(sessionProvider).voice;
        return SafeArea(
          child: FlatSection(
            children: [
              for (final v in TtsVoice.values)
                SettingsTile(
                  icon: PhosphorIconsRegular.userSound,
                  title: v.title,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Прослушать',
                        icon: const Icon(PhosphorIconsRegular.playCircle),
                        onPressed: () {
                          sheetRef
                              .read(sessionProvider.notifier)
                              .update((s) => s.copyWith(voice: v.name));
                          showListenSheet(
                            context,
                            sheetRef,
                            title: v.title,
                            text:
                                'Господи Иисусе Христе, Сыне Божий, помилуй меня.',
                          );
                        },
                      ),
                      if (currentVoice == v.name)
                        Icon(
                          PhosphorIconsRegular.check,
                          color: sheetContext.colors.goldStrong,
                        ),
                    ],
                  ),
                  onTap: () {
                    sheetRef
                        .read(sessionProvider.notifier)
                        .update((s) => s.copyWith(voice: v.name));
                    Navigator.pop(sheetContext);
                  },
                ),
            ],
          ),
        );
      },
    ),
  );

  void _pickTradition(BuildContext context, WidgetRef ref) =>
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: context.colors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        builder: (sheet) => SafeArea(
          child: FlatSection(
            children: [
              for (final t in Tradition.values)
                SettingsTile(
                  icon: PhosphorIconsRegular.church,
                  title: t.title,
                  subtitle: t.subtitle,
                  trailing: ref.read(sessionProvider).tradition == t
                      ? Icon(
                          PhosphorIconsRegular.check,
                          color: sheet.colors.goldStrong,
                        )
                      : const SizedBox.shrink(),
                  onTap: () {
                    Navigator.pop(sheet);
                    final n = ref.read(sessionProvider.notifier);
                    n.update((s) => s.copyWith(tradition: t));
                    final updated = ref.read(sessionProvider);
                    if (updated.pushEnabled) {
                      ref.read(pushServiceProvider).syncTopics(updated);
                    }
                  },
                ),
            ],
          ),
        ),
      );
}

class _PasswordConfirmSheet extends StatefulWidget {
  const _PasswordConfirmSheet();

  @override
  State<_PasswordConfirmSheet> createState() => _PasswordConfirmSheetState();
}

class _PasswordConfirmSheetState extends State<_PasswordConfirmSheet> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Подтвердите пароль', style: context.text.titleLarge),
          const SizedBox(height: 8),
          Text(
            'Для удаления аккаунта введите текущий пароль.',
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.textMuted,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            obscureText: true,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: 'Пароль'),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Подтвердить и удалить',
            onPressed: () => Navigator.pop(context, _ctrl.text),
          ),
        ],
      ),
    ),
  );
}
