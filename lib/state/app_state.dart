import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Locale, ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/local_store.dart';

enum Tradition { orthodox, catholic, protestant, exploring, undecided }

extension TraditionX on Tradition {
  String get title => switch (this) {
    Tradition.orthodox => 'Православие',
    Tradition.catholic => 'Католицизм',
    Tradition.protestant => 'Протестантизм',
    Tradition.exploring => 'Изучаю христианство',
    Tradition.undecided => 'Пока не определился',
  };

  String get subtitle => switch (this) {
    Tradition.orthodox =>
      'Синодальный перевод, юлианский календарь, православный молитвослов',
    Tradition.catholic =>
      'Католический канон, литургический календарь, Катехизис',
    Tradition.protestant =>
      '66 канонических книг Писания, ответы с опорой на Библию',
    Tradition.exploring => 'Общехристианские ответы, где нужно — обе позиции',
    Tradition.undecided => 'Можно выбрать позже в настройках',
  };

  /// Сколько книг Ветхого Завета показывать (без неканонических).
  int get oldTestamentBooks => 39;

  /// Православная (и синодальная) нумерация псалмов — по Септуагинте.
  bool get lxxPsalms => this != Tradition.catholic;
}

@immutable
class Session {
  const Session({
    this.onboarded = false,
    this.signedIn = false,
    this.name = '',
    this.tradition = Tradition.undecided,
    this.traditionConsent = false,
    this.goals = const {},
    this.aiConsent = false,
    this.privateAi = false,
    this.region = 'ru',
    this.joinedAt,
    this.voice = 'primary',
    this.themeMode = 'light',
    this.localeCode = 'ru',
    this.pushEnabled = true,
    this.hideNotificationBody = false,
    this.appLock = false,
    this.morningReminder = true,
    this.eveningReminder = true,
    this.morningHour = 8,
    this.morningMinute = 0,
    this.eveningHour = 21,
    this.eveningMinute = 0,
    this.readerScale = 1.0,
  });

  final bool onboarded;
  final bool signedIn;
  final String name;
  final Tradition tradition;

  /// Отдельное согласие хранить традицию в аккаунте и подбирать по ней
  /// уведомления. Без него традиция остаётся на устройстве.
  final bool traditionConsent;
  final Set<String> goals;
  final bool aiConsent;
  final bool privateAi;

  /// Контур хранения данных: ru — РФ и СНГ, int — остальные страны (раздел 2 ТЗ).
  final String region;

  /// Когда человек начал пользоваться приложением («История пути»).
  final DateTime? joinedAt;

  /// Голос озвучки: имя значения TtsVoice.
  final String voice;

  /// Тема: light / dark / system.
  final String themeMode;

  /// Язык интерфейса: ru / en.
  final String localeCode;

  /// Разрешены ли push-уведомления в приложении.
  final bool pushEnabled;

  /// Скрывать текст уведомлений на экране блокировки (сохраняется для будущей нативной настройки).
  final bool hideNotificationBody;

  /// Защита приложения Face ID / отпечатком.
  final bool appLock;

  final bool morningReminder;
  final bool eveningReminder;
  final int morningHour;
  final int morningMinute;
  final int eveningHour;
  final int eveningMinute;
  final double readerScale;

  bool get isGuest => !signedIn;

  ThemeMode get materialThemeMode => switch (themeMode) {
    'dark' => ThemeMode.dark,
    'system' => ThemeMode.system,
    _ => ThemeMode.light,
  };

  Locale get appLocale =>
      localeCode == 'en' ? const Locale('en') : const Locale('ru');

  Session copyWith({
    bool? onboarded,
    bool? signedIn,
    String? name,
    Tradition? tradition,
    bool? traditionConsent,
    Set<String>? goals,
    bool? aiConsent,
    bool? privateAi,
    String? region,
    DateTime? joinedAt,
    String? voice,
    String? themeMode,
    String? localeCode,
    bool? pushEnabled,
    bool? hideNotificationBody,
    bool? appLock,
    bool? morningReminder,
    bool? eveningReminder,
    int? morningHour,
    int? morningMinute,
    int? eveningHour,
    int? eveningMinute,
    double? readerScale,
  }) => Session(
    onboarded: onboarded ?? this.onboarded,
    signedIn: signedIn ?? this.signedIn,
    name: name ?? this.name,
    tradition: tradition ?? this.tradition,
    traditionConsent: traditionConsent ?? this.traditionConsent,
    goals: goals ?? this.goals,
    aiConsent: aiConsent ?? this.aiConsent,
    privateAi: privateAi ?? this.privateAi,
    region: region ?? this.region,
    joinedAt: joinedAt ?? this.joinedAt,
    voice: voice ?? this.voice,
    themeMode: themeMode ?? this.themeMode,
    localeCode: localeCode ?? this.localeCode,
    pushEnabled: pushEnabled ?? this.pushEnabled,
    hideNotificationBody: hideNotificationBody ?? this.hideNotificationBody,
    appLock: appLock ?? this.appLock,
    morningReminder: morningReminder ?? this.morningReminder,
    eveningReminder: eveningReminder ?? this.eveningReminder,
    morningHour: morningHour ?? this.morningHour,
    morningMinute: morningMinute ?? this.morningMinute,
    eveningHour: eveningHour ?? this.eveningHour,
    eveningMinute: eveningMinute ?? this.eveningMinute,
    readerScale: readerScale ?? this.readerScale,
  );

  Map<String, Object?> toJson() => {
    'onboarded': onboarded,
    'signedIn': signedIn,
    'name': name,
    'tradition': tradition.name,
    'traditionConsent': traditionConsent,
    'goals': goals.toList(),
    // V2: текст согласия уточнён (традиция передаётся в AI) — спрашиваем заново.
    'aiConsentV2': aiConsent,
    'privateAi': privateAi,
    'region': region,
    'joinedAt': joinedAt?.toIso8601String(),
    'voice': voice,
    'themeMode': themeMode,
    'localeCode': localeCode,
    'pushEnabled': pushEnabled,
    'hideNotificationBody': hideNotificationBody,
    'appLock': appLock,
    'morningReminder': morningReminder,
    'eveningReminder': eveningReminder,
    'morningHour': morningHour,
    'morningMinute': morningMinute,
    'eveningHour': eveningHour,
    'eveningMinute': eveningMinute,
    'readerScale': readerScale,
  };

  factory Session.fromJson(Map<String, Object?> j) => Session(
    onboarded: j['onboarded'] is bool ? j['onboarded'] as bool : false,
    signedIn: j['signedIn'] is bool ? j['signedIn'] as bool : false,
    name: j['name'] is String ? j['name'] as String : '',
    tradition:
        Tradition.values.asNameMap()[j['tradition']] ?? Tradition.undecided,
    traditionConsent: j['traditionConsent'] == true,
    goals: {
      for (final e in (j['goals'] is List ? j['goals'] as List : const []))
        if (e is String) e,
    },
    aiConsent: j['aiConsentV2'] == true,
    privateAi: j['privateAi'] is bool ? j['privateAi'] as bool : false,
    region: j['region'] is String ? j['region'] as String : 'ru',
    joinedAt: j['joinedAt'] is String
        ? DateTime.tryParse(j['joinedAt'] as String)
        : null,
    voice: j['voice'] is String ? j['voice'] as String : 'primary',
    themeMode: j['themeMode'] is String ? j['themeMode'] as String : 'light',
    localeCode: j['localeCode'] == 'en' ? 'en' : 'ru',
    pushEnabled: j['pushEnabled'] is bool ? j['pushEnabled'] as bool : true,
    hideNotificationBody: j['hideNotificationBody'] is bool
        ? j['hideNotificationBody'] as bool
        : false,
    appLock: j['appLock'] is bool ? j['appLock'] as bool : false,
    morningReminder: j['morningReminder'] is bool
        ? j['morningReminder'] as bool
        : true,
    eveningReminder: j['eveningReminder'] is bool
        ? j['eveningReminder'] as bool
        : true,
    morningHour: (j['morningHour'] as num?)?.toInt() ?? 8,
    morningMinute: (j['morningMinute'] as num?)?.toInt() ?? 0,
    eveningHour: (j['eveningHour'] as num?)?.toInt() ?? 21,
    eveningMinute: (j['eveningMinute'] as num?)?.toInt() ?? 0,
    readerScale: (j['readerScale'] as num?)?.toDouble() ?? 1.0,
  );
}

class SessionNotifier extends Notifier<Session> {
  static const _key = 'session';

  @override
  Session build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    return j is Map<String, Object?> ? Session.fromJson(j) : const Session();
  }

  @override
  set state(Session value) {
    super.state = value;
    ref.read(localStoreProvider).writeJson(_key, value.toJson());
  }

  void update(Session Function(Session s) fn) => state = fn(state);

  /// «Приватный AI»: при включении удаляются и беседы, и сохранённые ответы.
  void setPrivateAi(bool value) {
    update((s) => s.copyWith(privateAi: value));
    if (!value) return;
    ref.read(chatHistoryProvider.notifier).clear();
    ref.read(aiCacheProvider.notifier).clear();
  }

  void finishOnboarding({required bool signedIn}) => state = state.copyWith(
    onboarded: true,
    signedIn: signedIn,
    joinedAt: state.joinedAt ?? DateTime.now(),
  );

  /// Выход: все локальные данные удаляются с устройства.
  Future<void> signOut() async {
    await ref.read(localStoreProvider).clearAll();
    ref.invalidate(practicesProvider);
    ref.invalidate(journalProvider);
    ref.invalidate(myPrayersProvider);
    ref.invalidate(favoritePrayersProvider);
    ref.invalidate(aiCacheProvider);
    ref.invalidate(confessionListProvider);
    ref.invalidate(chatHistoryProvider);
    ref.invalidate(readerMarksProvider);
    ref.invalidate(readingProgressProvider);
    super.state = const Session();
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session>(
  SessionNotifier.new,
);

String _today() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Практики дня, отмеченные «сделано» (индикатор «3 из 5»). Сбрасываются каждый день.
class PracticesNotifier extends Notifier<Set<String>> {
  static const _key = 'practices';

  @override
  Set<String> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is Map && j['date'] == _today() && j['done'] is List) {
      return {
        for (final e in j['done'] as List)
          if (e is String) e,
      };
    }
    return const {};
  }

  void _save(Set<String> v) {
    state = v;
    ref.read(localStoreProvider).writeJson(_key, {
      'date': _today(),
      'done': v.toList(),
    });
  }

  void toggle(String id) =>
      _save(state.contains(id) ? ({...state}..remove(id)) : {...state, id});
  void markDone(String id) => _save({...state, id});
}

final practicesProvider = NotifierProvider<PracticesNotifier, Set<String>>(
  PracticesNotifier.new,
);

@immutable
class JournalEntry {
  const JournalEntry({
    required this.date,
    required this.text,
    required this.mood,
  });
  final DateTime date;
  final String text;
  final int mood;

  Map<String, Object?> toJson() => {
    'date': date.toIso8601String(),
    'text': text,
    'mood': mood,
  };
  factory JournalEntry.fromJson(Map<String, Object?> j) => JournalEntry(
    date:
        (j['date'] is String ? DateTime.tryParse(j['date'] as String) : null) ??
        DateTime.now(),
    text: j['text'] is String ? j['text'] as String : '',
    mood: ((j['mood'] as num?)?.toInt() ?? 2).clamp(0, 4),
  );
}

/// Дневник — в защищённом хранилище; после входа синхронизируется с аккаунтом.
class JournalNotifier extends Notifier<List<JournalEntry>> {
  static const _key = 'journal';

  @override
  List<JournalEntry> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is! List) return const [];
    return [
      for (final e in j)
        if (e is Map) JournalEntry.fromJson(e.cast<String, Object?>()),
    ];
  }

  void _save(List<JournalEntry> v) {
    state = v;
    ref.read(localStoreProvider).writeJson(_key, [
      for (final e in v) e.toJson(),
    ]);
  }

  void add(JournalEntry e) => _save([e, ...state]);

  /// Сравниваем по содержанию: после синхронизации объекты создаются заново.
  void remove(JournalEntry e) {
    final i = state.indexWhere(
      (x) => x.date == e.date && x.text == e.text && x.mood == e.mood,
    );
    if (i >= 0) _save([...state]..removeAt(i));
  }
}

final journalProvider = NotifierProvider<JournalNotifier, List<JournalEntry>>(
  JournalNotifier.new,
);

@immutable
class MyPrayer {
  const MyPrayer({
    required this.title,
    required this.text,
    this.aiGenerated = false,
  });
  final String title;
  final String text;
  final bool aiGenerated;

  Map<String, Object?> toJson() => {
    'title': title,
    'text': text,
    'ai': aiGenerated,
  };
  factory MyPrayer.fromJson(Map<String, Object?> j) => MyPrayer(
    title: j['title'] is String ? j['title'] as String : '',
    text: j['text'] is String ? j['text'] as String : '',
    aiGenerated: j['ai'] is bool ? j['ai'] as bool : false,
  );
}

class MyPrayersNotifier extends Notifier<List<MyPrayer>> {
  static const _key = 'my_prayers';

  @override
  List<MyPrayer> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is! List) return const [];
    return [
      for (final e in j)
        if (e is Map) MyPrayer.fromJson(e.cast<String, Object?>()),
    ];
  }

  void _save(List<MyPrayer> v) {
    state = v;
    ref.read(localStoreProvider).writeJson(_key, [
      for (final p in v) p.toJson(),
    ]);
  }

  void add(MyPrayer p) => _save([p, ...state]);
  void remove(MyPrayer p) => _save([...state]..remove(p));
}

final myPrayersProvider = NotifierProvider<MyPrayersNotifier, List<MyPrayer>>(
  MyPrayersNotifier.new,
);

/// Избранные молитвы из молитвослова (по id).
class FavoritePrayersNotifier extends Notifier<Set<String>> {
  static const _key = 'favorite_prayers';

  @override
  Set<String> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is! List) return const {};
    return {
      for (final e in j)
        if (e is String) e,
    };
  }

  void _save(Set<String> v) {
    state = v;
    ref.read(localStoreProvider).writeJson(_key, v.toList());
  }

  void toggle(String id) =>
      _save(state.contains(id) ? ({...state}..remove(id)) : {...state, id});
  bool isFavorite(String id) => state.contains(id);
}

final favoritePrayersProvider =
    NotifierProvider<FavoritePrayersNotifier, Set<String>>(
      FavoritePrayersNotifier.new,
    );

@immutable
class AiCacheEntry {
  const AiCacheEntry({
    required this.question,
    required this.answer,
    required this.updatedAt,
  });
  final String question;
  final String answer;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'q': question,
    'a': answer,
    'at': updatedAt.toIso8601String(),
  };

  factory AiCacheEntry.fromJson(Map<String, Object?> j) => AiCacheEntry(
    question: j['q'] is String ? j['q'] as String : '',
    answer: j['a'] is String ? j['a'] as String : '',
    updatedAt:
        DateTime.tryParse(j['at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}

/// Офлайн-кэш последних ответов AI (ключ — нормализованный вопрос + традиция).
class AiCacheNotifier extends Notifier<Map<String, AiCacheEntry>> {
  static const _key = 'ai_cache';
  static const _max = 40;

  @override
  Map<String, AiCacheEntry> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    final userCache = <String, AiCacheEntry>{};
    if (j is Map) {
      for (final e in j.entries) {
        if (e.key is String && e.value is Map) {
          final entry = AiCacheEntry.fromJson(
            (e.value as Map).cast<String, Object?>(),
          );
          if (entry.question.isNotEmpty && entry.answer.isNotEmpty) {
            userCache[e.key as String] = entry;
          }
        }
      }
    }
    return {..._defaultSeed, ...userCache};
  }

  static final Map<String, AiCacheEntry> _defaultSeed = () {
    final now = DateTime.now();
    final items = <(String, String)>[
      (
        'Почему Бог допускает страдания?',
        'Бог не сотворил зло и страдания — они вошли в мир через грехопадение и выбор человека. '
            'Господь уважает свободу нашей воли, но преображает даже скорби для духовного взросления и сострадания (Рим 8:28). '
            'Христос Сам разделил с нами страдание на Кресте, показав, что боль не бессмысленна и побеждена Воскресением.',
      ),
      (
        'Что такое Троица?',
        'Троица — основа христианской веры: Бог един по Своему существу, но троичен в Лицах — Отец, Сын и Святой Дух. '
            'Это не три бога, а один Бог в совершенном единстве любви. '
            'Отец предвечно рождает Сына и изводит Святого Духа, открываясь нам через Христа.',
      ),
      (
        'Как простить человека, который меня обидел?',
        'Прощение — это не оправдание чужого проступка, а освобождение своего сердца от горечи и мести (Мф 6:14–15). '
            'Начните с короткой молитвы за обидчика: «Господи, благослови его и умири моё сердце». '
            'Если простить тяжело — просите Бога о благодати, ведь прощение часто требует времени.',
      ),
      (
        'Почему христиане молятся святым?',
        'Молитва святым — это просьба об их молитвенном предстательстве перед Богом, как мы просим молиться за нас близких людей. '
            'У Бога все живы (Лк 20:38), и святые, пребывая в небесной Церкви, предстоят пред Господом в любви к нам.',
      ),
      (
        'Что значит «Предай Господу дела твои»?',
        'Слова из Притчей (16:3) значат доверить свои намерения Богу: трудиться честно, но результат и будущее отдавать в руки Божьи, прося Его благословения на всякое доброе дело.',
      ),
      (
        'Сравни: что такое Евхаристия в православии и католицизме?',
        'И в православии, и в католицизме Евхаристия — истинное Тело и Кровь Христа. '
            'Православие совершает Таинство на квасном хлебе с акцентом на эпиклезу (призывание Святого Духа). '
            'Католическая традиция использует пресный хлеб (облатки) и акцентирует установительные слова Спасителя.',
      ),
    ];

    final map = <String, AiCacheEntry>{};
    for (final t in Tradition.values) {
      for (final (q, a) in items) {
        map[keyFor(q, t)] = AiCacheEntry(
          question: q,
          answer: a,
          updatedAt: now,
        );
      }
    }
    return map;
  }();

  static String keyFor(String question, Tradition t) =>
      '${t.name}|${question.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';

  void put({
    required String question,
    required String answer,
    required Tradition tradition,
  }) {
    if (ref.read(sessionProvider).privateAi) return;
    if (question.trim().isEmpty || answer.trim().isEmpty) return;
    final k = keyFor(question, tradition);
    final next = {
      ...state,
      k: AiCacheEntry(
        question: question.trim(),
        answer: answer.trim(),
        updatedAt: DateTime.now(),
      ),
    };
    // Держим только свежие записи.
    final sorted = next.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    final trimmed = {for (final e in sorted.take(_max)) e.key: e.value};
    state = trimmed;
    ref.read(localStoreProvider).writeJson(_key, {
      for (final e in trimmed.entries) e.key: e.value.toJson(),
    });
  }

  /// Удалить сохранённые ответы; остаются только встроенные.
  void clear() {
    state = _defaultSeed;
    ref.read(localStoreProvider).writeJson(_key, const <String, Object?>{});
  }

  AiCacheEntry? get(String question, Tradition tradition) =>
      state[keyFor(question, tradition)];
}

final aiCacheProvider =
    NotifierProvider<AiCacheNotifier, Map<String, AiCacheEntry>>(
      AiCacheNotifier.new,
    );

@immutable
class StoredChatMessage {
  const StoredChatMessage({
    required this.fromUser,
    required this.text,
    required this.at,
    this.failed = false,
  });
  final bool fromUser;
  final String text;
  final DateTime at;
  final bool failed;

  Map<String, Object?> toJson() => {
    'u': fromUser,
    't': text,
    'at': at.toIso8601String(),
    'f': failed,
  };

  factory StoredChatMessage.fromJson(Map<String, Object?> j) =>
      StoredChatMessage(
        fromUser: j['u'] is bool ? j['u'] as bool : true,
        text: j['t'] is String ? j['t'] as String : '',
        at:
            (j['at'] is String ? DateTime.tryParse(j['at'] as String) : null) ??
            DateTime.fromMillisecondsSinceEpoch(0),
        failed: j['f'] is bool ? j['f'] as bool : false,
      );
}

/// История беседы AI на устройстве (не пишется при «Приватный AI»).
class ChatHistoryNotifier extends Notifier<List<StoredChatMessage>> {
  static const _key = 'chat_history';
  static const _max = 80;

  @override
  List<StoredChatMessage> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is! List) return const [];
    return [
      for (final e in j)
        if (e is Map) StoredChatMessage.fromJson(e.cast<String, Object?>()),
    ];
  }

  void _persist(List<StoredChatMessage> msgs) {
    final private = ref.read(sessionProvider).privateAi;
    if (private) {
      state = const [];
      ref.read(localStoreProvider).writeJson(_key, const []);
      return;
    }
    final trimmed = msgs.length > _max
        ? msgs.sublist(msgs.length - _max)
        : List<StoredChatMessage>.from(msgs);
    state = trimmed;
    ref.read(localStoreProvider).writeJson(_key, [
      for (final m in trimmed) m.toJson(),
    ]);
  }

  void saveAll(List<StoredChatMessage> msgs) => _persist(msgs);

  void clear() {
    state = const [];
    ref.read(localStoreProvider).writeJson(_key, const []);
  }
}

final chatHistoryProvider =
    NotifierProvider<ChatHistoryNotifier, List<StoredChatMessage>>(
      ChatHistoryNotifier.new,
    );

/// Список «Сказать священнику» — только на устройстве, в защищённом хранилище (раздел 8.4 ТЗ).
class ConfessionListNotifier extends Notifier<List<String>> {
  static const _key = 'confession_list';

  @override
  List<String> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is! List) return const [];
    return [
      for (final e in j)
        if (e is String) e,
    ];
  }

  void _save(List<String> v) {
    state = v;
    ref.read(localStoreProvider).writeJson(_key, v);
  }

  void addAll(Iterable<String> items) => _save({...state, ...items}.toList());
  void remove(String item) => _save([...state]..remove(item));
  void clear() => _save(const []);
}

final confessionListProvider =
    NotifierProvider<ConfessionListNotifier, List<String>>(
      ConfessionListNotifier.new,
    );

/// Отметки при чтении: выделения стихов, закладки и «нравится» по главам.
/// Ключ главы — «книга:глава», например `ps:22`.
@immutable
class ChapterMarks {
  const ChapterMarks({
    this.highlights = const {},
    this.bookmarked = false,
    this.liked = false,
  });
  final Set<int> highlights;
  final bool bookmarked;
  final bool liked;

  ChapterMarks copyWith({
    Set<int>? highlights,
    bool? bookmarked,
    bool? liked,
  }) => ChapterMarks(
    highlights: highlights ?? this.highlights,
    bookmarked: bookmarked ?? this.bookmarked,
    liked: liked ?? this.liked,
  );

  bool get isEmpty => highlights.isEmpty && !bookmarked && !liked;

  Map<String, Object?> toJson() => {
    'h': highlights.toList(),
    'b': bookmarked,
    'l': liked,
  };
  factory ChapterMarks.fromJson(Map<String, Object?> j) => ChapterMarks(
    highlights: {
      for (final e in (j['h'] is List ? j['h'] as List : const []))
        if (e is int) e else if (e is num) e.toInt(),
    },
    bookmarked: j['b'] as bool? ?? false,
    liked: j['l'] as bool? ?? false,
  );
}

class ReaderMarksNotifier extends Notifier<Map<String, ChapterMarks>> {
  static const _key = 'reader_marks';

  @override
  Map<String, ChapterMarks> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is! Map) return const {};
    return {
      for (final e in j.entries)
        if (e.key is String && e.value is Map)
          e.key as String: ChapterMarks.fromJson(
            (e.value as Map).cast<String, Object?>(),
          ),
    };
  }

  void edit(String chapterKey, ChapterMarks Function(ChapterMarks m) fn) {
    final next = fn(state[chapterKey] ?? const ChapterMarks());
    final map = {...state};
    next.isEmpty ? map.remove(chapterKey) : map[chapterKey] = next;
    state = map;
    ref.read(localStoreProvider).writeJson(_key, {
      for (final e in map.entries) e.key: e.value.toJson(),
    });
  }
}

final readerMarksProvider =
    NotifierProvider<ReaderMarksNotifier, Map<String, ChapterMarks>>(
      ReaderMarksNotifier.new,
    );

/// Прогресс чтения по книгам: где остановились (глава и стих).
@immutable
class ReadingSpot {
  const ReadingSpot({
    required this.bookId,
    required this.chapter,
    this.verse = 1,
    required this.updatedAt,
  });
  final String bookId;
  final int chapter;
  final int verse;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'bookId': bookId,
    'chapter': chapter,
    'verse': verse,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory ReadingSpot.fromJson(Map<String, Object?> j) => ReadingSpot(
    bookId: j['bookId'] is String ? j['bookId'] as String : '',
    chapter: (j['chapter'] as num?)?.toInt() ?? 1,
    verse: (j['verse'] as num?)?.toInt() ?? 1,
    updatedAt:
        DateTime.tryParse(j['updatedAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}

class ReadingProgressNotifier extends Notifier<Map<String, ReadingSpot>> {
  static const _key = 'reading_progress';

  @override
  Map<String, ReadingSpot> build() {
    final j = ref.read(localStoreProvider).readJson(_key);
    if (j is! Map) return const {};
    final out = <String, ReadingSpot>{};
    for (final e in j.entries) {
      if (e.key is String && e.value is Map) {
        final spot = ReadingSpot.fromJson(
          (e.value as Map).cast<String, Object?>(),
        );
        if (spot.bookId.isNotEmpty) out[e.key as String] = spot;
      }
    }
    return out;
  }

  void save({required String bookId, required int chapter, int verse = 1}) {
    final spot = ReadingSpot(
      bookId: bookId,
      chapter: chapter,
      verse: verse < 1 ? 1 : verse,
      updatedAt: DateTime.now(),
    );
    final map = {...state, bookId: spot};
    state = map;
    ref.read(localStoreProvider).writeJson(_key, {
      for (final e in map.entries) e.key: e.value.toJson(),
    });
  }

  ReadingSpot? get last {
    if (state.isEmpty) return null;
    return state.values.reduce(
      (a, b) => a.updatedAt.isAfter(b.updatedAt) ? a : b,
    );
  }
}

final readingProgressProvider =
    NotifierProvider<ReadingProgressNotifier, Map<String, ReadingSpot>>(
      ReadingProgressNotifier.new,
    );

final lastReadingProvider = Provider<ReadingSpot?>((ref) {
  final map = ref.watch(readingProgressProvider);
  if (map.isEmpty) return null;
  return map.values.reduce((a, b) => a.updatedAt.isAfter(b.updatedAt) ? a : b);
});
