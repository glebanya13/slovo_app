import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/app_actions.dart';
import '../../core/local_store.dart';
import '../../data/mock_data.dart';
import '../../design/widgets.dart';
import '../../state/app_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Настроения из макета (экран 10): цветные «смайлы».
const moods = [
  (
    PhosphorIconsRegular.smileySad,
    'Тяжело',
    [Color(0xFFF5A15A), Color(0xFFE07A2E)],
  ),
  (
    PhosphorIconsRegular.smileyMeh,
    'Грустно',
    [Color(0xFFFBD56B), Color(0xFFF0B63A)],
  ),
  (
    PhosphorIconsRegular.smileyBlank,
    'Спокойно',
    [Color(0xFF9FDABD), Color(0xFF6DC29B)],
  ),
  (
    PhosphorIconsRegular.smiley,
    'Хорошо',
    [Color(0xFF9FCDF0), Color(0xFF6CB0E3)],
  ),
  (
    PhosphorIconsRegular.smileyWink,
    'Радостно',
    [Color(0xFFCDBDF5), Color(0xFFA78CE8)],
  ),
];

class MoodFace extends StatelessWidget {
  const MoodFace(
    this.index, {
    super.key,
    this.size = 56,
    this.selected = false,
    this.onTap,
  });
  final int index;
  final double size;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, label, colors) = moods[index.clamp(0, moods.length - 1)];
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          scale: selected ? 1.1 : 1,
          duration: const Duration(milliseconds: 150),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors,
              ),
              border: Border.all(
                color: selected ? context.colors.gold : context.colors.surface,
                width: selected ? 3 : 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: colors.last.withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(
              icon,
              color: Colors.black.withValues(alpha: 0.55),
              size: size * 0.62,
            ),
          ),
        ),
      ),
    );
  }
}

/// JRN-01 — дневник (макет, экран 10): запись прямо на экране + список записей.
class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key});

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  final _text = TextEditingController();
  int? _mood;

  static const _draftKey = 'journal_draft';
  late final LocalStore _store = ref.read(localStoreProvider);
  Timer? _draftTimer;
  String _lastText = '';

  @override
  void initState() {
    super.initState();
    final draft = _store.readJson(_draftKey);
    if (draft is Map) {
      if (draft['text'] is String) _text.text = draft['text'] as String;
      final mood = draft['mood'];
      if (mood is int && mood >= 0 && mood < moods.length) _mood = mood;
    }
    _lastText = _text.text;
    _text.addListener(() {
      if (_text.text == _lastText) return; // двигался только курсор
      _lastText = _text.text;
      _draftChanged();
    });
  }

  /// Черновик сохраняется в защищённое хранилище: система может закрыть
  /// приложение, пока телефон заблокирован.
  void _draftChanged() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), _writeDraft);
  }

  void _writeDraft() {
    _draftTimer?.cancel();
    final empty = _text.text.trim().isEmpty && _mood == null;
    unawaited(
      _store.writeJson(
        _draftKey,
        empty ? null : {'text': _text.text, 'mood': _mood},
      ),
    );
  }

  @override
  void dispose() {
    if (_draftTimer?.isActive ?? false) _writeDraft();
    _text.dispose();
    super.dispose();
  }

  void _setMood(int i) {
    setState(() => _mood = i);
    _draftChanged();
  }

  void _open(JournalEntry e) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => JournalEntryView(e)));

  void _save() {
    if (_text.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Напиши хотя бы пару слов')));
      return;
    }
    ref
        .read(journalProvider.notifier)
        .add(
          JournalEntry(
            date: DateTime.now(),
            text: _text.text.trim(),
            mood: _mood ?? 2,
          ),
        );
    _text.clear();
    setState(() => _mood = null);
    _writeDraft();
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Запись сохранена')));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final entries = ref.watch(journalProvider);
    final now = DateTime.now();
    final start = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
    final daysWithEntries = {
      for (final e in entries) DateTime(e.date.year, e.date.month, e.date.day),
    };

    return Scaffold(
      appBar: appHeader(
        context,
        'Дневник',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Icon(
              PhosphorIconsRegular.lock,
              color: c.text.withValues(alpha: 0.7),
              size: 22,
            ),
          ),
        ],
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          AppCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Сегодня',
                  style: t.bodySmall?.copyWith(
                    color: c.text.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${now.day} ${monthGen[now.month - 1]} ${now.year}',
                  style: t.titleMedium?.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              const [
                                'Пн',
                                'Вт',
                                'Ср',
                                'Чт',
                                'Пт',
                                'Сб',
                                'Вс',
                              ][i],
                              style: t.bodySmall?.copyWith(color: c.textMuted),
                            ),
                            const SizedBox(height: 8),
                            Builder(
                              builder: (context) {
                                final d = start.add(Duration(days: i));
                                final isToday =
                                    d.day == now.day && d.month == now.month;
                                return Container(
                                  width: 36,
                                  height: 36,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: isToday
                                        ? LinearGradient(
                                            colors: c.goldGradient,
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                          )
                                        : null,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${d.day}',
                                        style: t.bodyMedium?.copyWith(
                                          color: isToday ? c.onGold : c.text,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (daysWithEntries.contains(d) &&
                                          !isToday)
                                        Container(
                                          width: 4,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: c.gold,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Text(
            'За что ты сегодня благодарен?',
            style: t.titleMedium?.copyWith(fontSize: 16.5),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _text,
            minLines: 4,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: 'Напиши свои мысли...',
              suffixIcon: Padding(
                padding: const EdgeInsets.only(bottom: 60),
                child: IconButton(
                  tooltip: 'Сказать голосом',
                  onPressed: () => dictateInto(context, _text),
                  icon: Icon(
                    PhosphorIconsRegular.microphone,
                    color: c.textMuted,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            'Как прошёл твой день?',
            style: t.titleMedium?.copyWith(fontSize: 16.5),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0; i < moods.length; i++)
                Expanded(
                  child: Column(
                    children: [
                      MoodFace(
                        i,
                        selected: _mood == i,
                        onTap: () => _setMood(i),
                      ),
                      const SizedBox(height: 8),
                      ExcludeSemantics(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            moods[i].$2,
                            style: t.bodySmall?.copyWith(
                              fontWeight: _mood == i ? FontWeight.w700 : null,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 26),
          PrimaryButton(label: 'Сохранить запись', onPressed: _save),
          if (entries.isNotEmpty) ...[
            const SectionHeader('Мои записи'),
            for (final e in entries) ...[
              AppCard(
                onTap: () => _open(e),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MoodFace(e.mood, size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _entryCaption(e),
                            style: t.bodySmall?.copyWith(color: c.textMuted),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Удалить запись',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _confirmDelete(context, ref, e),
                          icon: Icon(
                            PhosphorIconsRegular.trash,
                            size: 20,
                            color: c.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      e.text,
                      style: t.bodyMedium,
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                    ),
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: c.goldStrong,
                          ),
                          onPressed: () => _open(e),
                          child: const Text('Открыть'),
                        ),
                        _AskAiButton(e),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
          const SizedBox(height: 8),
          Center(
            child: Text(
              ref.watch(sessionProvider).isGuest
                  ? 'Записи хранятся только на этом устройстве'
                  : 'Записи защищены на устройстве и синхронизируются с аккаунтом',
              textAlign: TextAlign.center,
              style: t.bodySmall?.copyWith(color: c.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

String _entryCaption(JournalEntry e) =>
    '${formatDate(e.date)} · ${moods[e.mood].$2}';

/// true — запись удалена.
Future<bool> _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  JournalEntry e,
) async {
  final journal = ref.read(journalProvider.notifier);
  final ok = await showBrandConfirm(
    context,
    title: 'Удалить запись?',
    body: 'Восстановить её будет нельзя.',
    action: 'Удалить',
    danger: true,
  );
  if (ok) journal.remove(e);
  return ok;
}

class _AskAiButton extends StatelessWidget {
  const _AskAiButton(this.entry);
  final JournalEntry entry;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(foregroundColor: context.colors.goldStrong),
    onPressed: () => context.push(
      '/chat?q=${Uri.encodeComponent('Помоги разобраться с записью в дневнике: ${entry.text}')}',
    ),
    icon: const Icon(PhosphorIconsRegular.sparkle, size: 18),
    label: const Text('Разобраться с AI'),
  );
}

/// Запись целиком.
class JournalEntryView extends ConsumerWidget {
  const JournalEntryView(this.entry, {super.key});
  final JournalEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    return Scaffold(
      appBar: appHeader(
        context,
        'Запись',
        actions: [
          IconButton(
            tooltip: 'Удалить запись',
            onPressed: () async {
              if (await _confirmDelete(context, ref, entry) &&
                  context.mounted) {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(PhosphorIconsRegular.trash, size: 22),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Row(
            children: [
              MoodFace(entry.mood, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _entryCaption(entry),
                  style: t.bodyMedium?.copyWith(color: c.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SelectableText(entry.text, style: t.bodyLarge),
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerRight, child: _AskAiButton(entry)),
        ],
      ),
    );
  }
}

/// JRN-02 — отдельная запись (из уведомлений и «Мой день»).
class JournalEntryScreen extends StatelessWidget {
  const JournalEntryScreen({super.key});

  @override
  Widget build(BuildContext context) => const JournalScreen();
}
