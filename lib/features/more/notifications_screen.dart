import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/account.dart';
import '../../core/local_reminders.dart';
import '../../design/widgets.dart';
import '../../state/app_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// NOTIF-01 — список напоминаний и статус уведомлений.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _sync(WidgetRef ref) => rescheduleReminders(
    session: ref.read(sessionProvider),
    reminders: ref.read(localReminderProvider),
    push: ref.read(pushServiceProvider),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final s = ref.watch(sessionProvider);
    final n = ref.read(sessionProvider.notifier);
    final morning = TimeOfDay(
      hour: s.morningHour,
      minute: s.morningMinute,
    ).format(context);
    final evening = TimeOfDay(
      hour: s.eveningHour,
      minute: s.eveningMinute,
    ).format(context);

    return Scaffold(
      appBar: appHeader(context, 'Уведомления'),
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          AppCard(
            color: c.surfaceWarm,
            child: Text(
              s.pushEnabled
                  ? 'Локальные напоминания включены. Нажмите на строку, чтобы изменить время.'
                  : 'Уведомления выключены. Включите переключатель ниже, чтобы получать напоминания.',
              style: t.bodyMedium,
            ),
          ),
          const SectionHeader('Напоминания'),
          GroupCard(
            children: [
              ListRowCard(
                leading: PastelIcon(
                  PhosphorIconsRegular.cloudSun,
                  Pastel.honey,
                  size: 44,
                  square: true,
                ),
                title: 'Утреннее напоминание',
                subtitle: s.morningReminder && s.pushEnabled
                    ? 'Каждый день в $morning'
                    : 'Выключено',
                trailing: BrandToggle(
                  value: s.morningReminder && s.pushEnabled,
                  onChanged: (v) async {
                    n.update(
                      (x) => x.copyWith(
                        morningReminder: v,
                        pushEnabled: v || x.eveningReminder,
                      ),
                    );
                    await _sync(ref);
                  },
                ),
                onTap: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: s.morningHour,
                      minute: s.morningMinute,
                    ),
                  );
                  if (picked == null || !context.mounted) return;
                  n.update(
                    (x) => x.copyWith(
                      morningHour: picked.hour,
                      morningMinute: picked.minute,
                      morningReminder: true,
                      pushEnabled: true,
                    ),
                  );
                  await _sync(ref);
                },
              ),
              ListRowCard(
                leading: PastelIcon(
                  PhosphorIconsRegular.moon,
                  Pastel.lavender,
                  size: 44,
                  square: true,
                ),
                title: 'Вечернее напоминание',
                subtitle: s.eveningReminder && s.pushEnabled
                    ? 'Каждый день в $evening'
                    : 'Выключено',
                trailing: BrandToggle(
                  value: s.eveningReminder && s.pushEnabled,
                  onChanged: (v) async {
                    n.update(
                      (x) => x.copyWith(
                        eveningReminder: v,
                        pushEnabled: v || x.morningReminder,
                      ),
                    );
                    await _sync(ref);
                  },
                ),
                onTap: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: s.eveningHour,
                      minute: s.eveningMinute,
                    ),
                  );
                  if (picked == null || !context.mounted) return;
                  n.update(
                    (x) => x.copyWith(
                      eveningHour: picked.hour,
                      eveningMinute: picked.minute,
                      eveningReminder: true,
                      pushEnabled: true,
                    ),
                  );
                  await _sync(ref);
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Нажмите на уведомление, чтобы открыть молитву или вечерний разбор.',
            style: t.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ),
    );
  }
}
