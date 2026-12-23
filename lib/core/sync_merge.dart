import 'dart:convert';

/// Результат слияния: что записать в облако и что оставить на телефоне.
typedef MergeResult = ({Object? cloud, Object? local});

/// Единая запись JSON: Firestore меняет порядок ключей и вид чисел (1.0 → 1).
String canonicalJson(Object? v) => jsonEncode(_canonical(v));

Object? _canonical(Object? v) => switch (v) {
  final Map<Object?, Object?> m => {
    for (final k in m.keys.map((k) => '$k').toList()..sort())
      k: _canonical(m[k]),
  },
  final List<Object?> l => [for (final e in l) _canonical(e)],
  final double d when d.isFinite && d == d.roundToDouble() => d.toInt(),
  _ => v,
};

bool sameJson(Object? a, Object? b) => canonicalJson(a) == canonicalJson(b);

/// Значение в том виде, в каком его можно отправить в облако:
/// традиция (религиозные взгляды) — только при отдельном согласии.
Object? cloudView(String key, Object? value) {
  if (key != 'session' || value is! Map) return value;
  if (value['traditionConsent'] == true) return value;
  return {...value}..remove('tradition');
}

/// Трёхстороннее слияние. [base] — последняя версия, общая с облаком;
/// null — телефон ещё не синхронизировался с этим аккаунтом (данные гостя).
MergeResult mergeForSync(
  String key, {
  required Object? base,
  required Object? local,
  required Object? remote,
}) {
  final mine = cloudView(key, local);
  // Документа в облаке нет — это не «всё удалено», а «ещё не загружали».
  if (remote == null) return (cloud: mine, local: local);
  if (local == null) return (cloud: cloudView(key, remote), local: remote);

  final merged = switch (key) {
    'journal' => _byDate(_mergeList(base, mine, remote)),
    'my_prayers' || 'favorite_prayers' => _mergeList(base, mine, remote),
    'practices' => _mergePractices(base, mine, remote),
    'reader_marks' => _mergeMap(base, mine, remote, _mergeMarks),
    'reading_progress' => _mergeMap(base, mine, remote, _newestSpot),
    'session' => _mergeSession(base, mine, remote),
    _ => remote,
  };

  var forPhone = merged;
  if (key == 'session' &&
      merged is Map &&
      !merged.containsKey('tradition') &&
      local is Map &&
      local.containsKey('tradition')) {
    forPhone = {...merged, 'tradition': local['tradition']};
  }
  return (cloud: cloudView(key, merged), local: forPhone);
}

List<Object?> _list(Object? v) => v is List ? v : const [];
Map<Object?, Object?> _map(Object? v) => v is Map ? v : const {};

/// Остаётся то, что есть у обеих сторон, и то, что одна из них добавила.
/// Если запись была общей, а у одной стороны её нет — её удалили.
List<Object?> _mergeList(Object? base, Object? local, Object? remote) {
  final was = {for (final e in _list(base)) canonicalJson(e)};
  final mine = {for (final e in _list(local)) canonicalJson(e): e};
  final theirs = {for (final e in _list(remote)) canonicalJson(e): e};
  return [
    for (final e in mine.entries)
      if (theirs.containsKey(e.key) || !was.contains(e.key)) e.value,
    for (final e in theirs.entries)
      if (!mine.containsKey(e.key) && !was.contains(e.key)) e.value,
  ];
}

List<Object?> _byDate(List<Object?> entries) {
  String date(Object? e) => e is Map ? '${e['date'] ?? ''}' : '';
  final indexed = entries.indexed.toList()
    ..sort((a, b) {
      final c = date(b.$2).compareTo(date(a.$2));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

Map<String, Object?> _mergeMap(
  Object? base,
  Object? local,
  Object? remote,
  Object? Function(String key, Object? base, Object? mine, Object? theirs)
  onConflict,
) {
  final was = _map(base), mine = _map(local), theirs = _map(remote);
  final out = <String, Object?>{};
  for (final k in {...theirs.keys, ...mine.keys}) {
    final key = '$k';
    final Object? value;
    if (sameJson(mine[k], theirs[k])) {
      value = theirs[k];
    } else if (was.containsKey(k) && sameJson(mine[k], was[k])) {
      value = theirs[k]; // изменило только облако
    } else if (sameJson(theirs[k], was[k])) {
      value = mine[k]; // изменил только телефон
    } else if (mine[k] == null || theirs[k] == null) {
      value = mine[k] ?? theirs[k]; // правка важнее удаления
    } else {
      value = onConflict(key, was[k], mine[k], theirs[k]);
    }
    if (value != null) out[key] = value;
  }
  return out;
}

Object? _mergeMarks(String _, Object? base, Object? mine, Object? theirs) {
  final b = _map(base), m = _map(mine), t = _map(theirs);
  bool flag(String k) =>
      (m[k] == true) == (b[k] == true) ? t[k] == true : m[k] == true;
  return {
    'h': _mergeList(b['h'], m['h'], t['h']),
    'b': flag('b'),
    'l': flag('l'),
  };
}

Object? _newestSpot(String _, Object? base, Object? mine, Object? theirs) {
  String at(Object? v) => '${_map(v)['updatedAt'] ?? ''}';
  return at(mine).compareTo(at(theirs)) >= 0 ? mine : theirs;
}

Object? _mergePractices(Object? base, Object? local, Object? remote) {
  final m = _map(local), t = _map(remote), b = _map(base);
  final byDay = '${m['date'] ?? ''}'.compareTo('${t['date'] ?? ''}');
  if (byDay != 0) return byDay > 0 ? local : remote;
  final was = b['date'] == m['date'] ? b['done'] : null;
  return {'date': m['date'], 'done': _mergeList(was, m['done'], t['done'])};
}

Object? _mergeSession(Object? base, Object? local, Object? remote) {
  final m = _map(local), t = _map(remote);
  final firstSync = base == null;
  return {
    ..._mergeMap(
      base,
      local,
      remote,
      (_, _, mine, theirs) => firstSync ? theirs : mine,
    ),
    for (final k in ['onboarded', 'signedIn']) k: m[k] == true || t[k] == true,
    // При первом входе защита, включённая на телефоне, не отключается.
    if (firstSync)
      for (final k in ['privateAi', 'appLock']) k: m[k] == true || t[k] == true,
  };
}
