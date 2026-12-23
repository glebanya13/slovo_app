import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/app_actions.dart';
import '../../core/l10n.dart';
import '../../design/widgets.dart';
import '../../state/app_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// PROF-01 / MORE-01 — Профиль.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final s = ref.watch(sessionProvider);
    final journal = ref.watch(journalProvider).length;
    final prayers = ref.watch(myPrayersProvider).length;
    final bookmarks = ref
        .watch(readerMarksProvider)
        .values
        .where((m) => m.bookmarked)
        .length;
    final fbUser = FirebaseAuth.instance.currentUser;
    final profileName = s.name.isNotEmpty
        ? s.name
        : (fbUser?.displayName?.trim() ?? '');
    final profileEmail = fbUser?.email?.trim() ?? '';

    return Scaffold(
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppSpace.page,
            4,
            AppSpace.page,
            28,
          ),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: context.tr('Настройки', 'Settings'),
                onPressed: () => context.go('/more/settings'),
                icon: const Icon(PhosphorIconsRegular.gear),
              ),
            ),
            Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: c.surface, width: 3),
                  ),
                  child: const Photo(
                    'avatar_landscape',
                    radius: 44,
                    width: 88,
                    height: 88,
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              s.isGuest
                                  ? context.tr('Гость', 'Guest')
                                  : (profileName.isEmpty
                                        ? context.tr(
                                            'Мой профиль',
                                            'My profile',
                                          )
                                        : profileName),
                              style: t.headlineSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Изменить имя',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: Icon(
                              PhosphorIconsRegular.pencilSimple,
                              size: 18,
                              color: c.goldStrong,
                            ),
                            onPressed: () =>
                                _editName(context, ref, profileName),
                          ),
                        ],
                      ),
                      if (!s.isGuest && profileEmail.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          profileEmail,
                          style: t.bodySmall?.copyWith(color: c.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        context.tr('Иду вместе с Богом', 'Walking with God'),
                        style: t.bodyMedium?.copyWith(color: c.textMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.tradition.title,
                        style: t.bodySmall?.copyWith(color: c.goldStrong),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (s.isGuest) ...[
              const SizedBox(height: 14),
              PrimaryButton(
                label: context.tr(
                  'Войти, чтобы не потерять данные',
                  'Sign in to keep your data',
                ),
                onPressed: () => context.push('/auth'),
              ),
            ],
            const SizedBox(height: AppSpace.xxl),
            Row(
              children: [
                _Stat(
                  value: '$journal',
                  label: context.tr('записей\nв дневнике', 'journal\nentries'),
                ),
                Container(width: 1, height: 40, color: c.border),
                _Stat(
                  value: '$prayers',
                  label: context.tr('моих\nмолитв', 'my\nprayers'),
                ),
                Container(width: 1, height: 40, color: c.border),
                _Stat(
                  value: '$bookmarks',
                  label: context.tr('закладок\nв Библии', 'Bible\nbookmarks'),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.xxl),
            FlatSection(
              children: [
                SettingsTile(
                  icon: PhosphorIconsRegular.chartLine,
                  iconColor: c.gold,
                  title: context.tr('История пути', 'Journey history'),
                  onTap: () => context.go('/more/history'),
                ),
                SettingsTile(
                  icon: PhosphorIconsRegular.notePencil,
                  iconColor: c.gold,
                  title: context.tr('Мой дневник', 'My journal'),
                  onTap: () => context.go('/more/journal'),
                ),
                SettingsTile(
                  icon: PhosphorIconsRegular.flowerLotus,
                  iconColor: c.gold,
                  title: context.tr('Подготовка к исповеди', 'Confession prep'),
                  onTap: () => context.push('/confession'),
                ),
                SettingsTile(
                  icon: PhosphorIconsRegular.gear,
                  iconColor: c.gold,
                  title: context.tr('Настройки', 'Settings'),
                  onTap: () => context.go('/more/settings'),
                ),
                SettingsTile(
                  icon: PhosphorIconsRegular.bell,
                  iconColor: c.gold,
                  title: context.tr('Уведомления', 'Notifications'),
                  onTap: () => context.push('/notifications'),
                ),
                SettingsTile(
                  icon: PhosphorIconsRegular.info,
                  iconColor: c.gold,
                  title: context.tr('Помощь и поддержка', 'Help & support'),
                  onTap: () => context.push('/more/support'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editName(
    BuildContext context,
    WidgetRef ref,
    String currentName,
  ) async {
    final saved = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _EditNameSheet(initialName: currentName),
    );
    if (saved == null || !context.mounted) return;
    ref.read(sessionProvider.notifier).update((s) => s.copyWith(name: saved));
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && !user.isAnonymous) {
      unawaited(user.updateDisplayName(saved).catchError((_) {}));
      unawaited(
        FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .set({'name': saved}, SetOptions(merge: true))
            .catchError((_) {}),
      );
    }
    showSnack(context, saved.isEmpty ? 'Имя очищено' : 'Имя сохранено');
  }
}

class _EditNameSheet extends StatefulWidget {
  const _EditNameSheet({required this.initialName});
  final String initialName;

  @override
  State<_EditNameSheet> createState() => _EditNameSheetState();
}

class _EditNameSheetState extends State<_EditNameSheet> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialName,
  );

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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Имя в профиле', style: context.text.titleLarge),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              hintText: 'Как к вам обращаться?',
            ),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Сохранить',
            onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
          ),
        ],
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(value, style: context.text.headlineSmall),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: context.text.bodySmall?.copyWith(
            color: context.colors.textMuted,
            fontSize: 11.5,
          ),
        ),
      ],
    ),
  );
}
