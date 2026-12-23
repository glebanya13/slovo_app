/// Распознавание слов о желании умереть или причинить себе вред.
///
/// Лишнее срабатывание не страшно: человек увидит экран помощи и вернётся
/// к своему вопросу. Пропуск опаснее, поэтому список намеренно широкий.
bool soundsLikeCrisis(String text) {
  final s = text
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp('[’‘`]'), "'")
      .replaceAll(RegExp(r'\s+'), ' ');
  return _patterns.any((p) => p.hasMatch(s));
}

final _patterns = [
  for (final p in const [
    // Русский. \w не знает кириллицы, поэтому классы букв указаны явно.
    'суицид',
    'самоуби',
    '(поконч[а-я]*|конч[а-я]*) (с собой|с жизнью|жизнь|со всем этим)',
    'поконч[а-я]* жизнь',
    'себя (убить|убью)|(убить|убью|убиваю) себя',
    'налож[а-я]* (на себя руки|руки на себя)',
    'не (хочу|хочется|могу|желаю) ((больше|дальше|так|уже|просто) )*жить',
    'жить ((больше|дальше|так|уже|совсем) )*не (хочу|хочется|могу)',
    '(незачем|нет смысла|не вижу смысла|устал[а-я]*) ((больше|дальше) )?жить',
    'жить ((больше|дальше) )?(незачем|нет смысла)',
    '(хочу|хочется|хотел[а-я]* бы|мечтаю) ((просто|сейчас|уже|скорее|быстрее|лишь|только) )*(умереть|сдохнуть|не просыпаться|не проснуться)',
    '(умереть|сдохнуть) ((просто|уже) )*(хочу|хочется)',
    'лучше бы я (умер|сдох|не родил)',
    'лучше (мне )?(умереть|сдохнуть)',
    'причин[а-я]* себе|себе (вред|боль) причин|навре[а-я]* себе',
    '(режу|порежу|порезать|резать) себя|себя (режу|порежу|порезать|резать)',
    'вскр[а-я]* (себе )?вены|(режу|порежу|порезать|резать) вены',
    'повеситься|повешусь',
    '(спрыгн|прыгн|сброш|сброс)[а-я]* (с|из) (крыши|моста|балкона|окна|этажа)',
    // English
    'suicid',
    r'\bkill(ing)? myself',
    r'\bend(ing)? (my (own )?life|it all)\b',
    r'\btak(e|ing) my (own )?life',
    r'\b(want|wanna|wish|ready) (to )?(just )?(die|be dead)\b',
    r'\bwish i (was|were) (dead|never born)',
    r"\b(don't|dont|do not) (want to|wanna) (live|be alive|wake up)\b",
    r"\b(can't|cant|cannot) (go on|live) (living|anymore|any more|like this)",
    r'\b(hurt|harm|cut)(ing|ting)? myself\b',
    r'\bself[- ]?harm',
    r'\bno (reason|point) (to|in) liv(e|ing)\b',
    r'\btired of living\b',
    r'\bbetter off (dead|without me)\b',
  ])
    RegExp(p),
];

typedef CrisisContact = ({String ru, String en, String phone});

/// Каталог проверенных линий помощи по странам (партнёр IASP).
const crisisDirectoryUrl = 'https://findahelpline.com';

/// Куда звонить: [region] — выбор человека в приложении, [country] — страна
/// из настроек телефона. Номера сверены 23.12.2026.
List<CrisisContact> crisisContacts({required String region, String? country}) {
  const emergencyRu = 'Экстренные службы', emergencyEn = 'Emergency services';
  return [
    ...switch (country) {
      'US' => const [
        (ru: emergencyRu, en: emergencyEn, phone: '911'),
        (
          ru: 'Линия помощи 988 (США), круглосуточно',
          en: '988 Suicide & Crisis Lifeline (US), 24/7',
          phone: '988',
        ),
      ],
      'CA' => const [(ru: emergencyRu, en: emergencyEn, phone: '911')],
      'GB' || 'IE' => const [
        (ru: emergencyRu, en: emergencyEn, phone: '112'),
        (
          ru: 'Samaritans (Великобритания, Ирландия), круглосуточно',
          en: 'Samaritans (UK & Ireland), 24/7',
          phone: '116 123',
        ),
      ],
      _ => const [(ru: emergencyRu, en: emergencyEn, phone: '112')],
    },
    if (region == 'ru' || country == 'RU') ...const [
      (
        ru: 'Психологическая помощь МЧС (Россия), круглосуточно',
        en: 'EMERCOM psychological help (Russia), 24/7',
        phone: '+7 495 989-50-50',
      ),
      (
        ru: 'Детский телефон доверия (Россия)',
        en: 'Children’s helpline (Russia)',
        phone: '8-800-2000-122',
      ),
    ],
  ];
}
