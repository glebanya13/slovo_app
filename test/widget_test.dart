import 'dart:io';

import 'package:slovo_app/core/smooth_stream.dart';
import 'package:slovo_app/core/tts_service.dart';
import 'package:slovo_app/data/mock_data.dart';
import 'package:slovo_app/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(
    () =>
        Bible.loadFromBytes(File('assets/bible_ru.json.gz').readAsBytesSync()),
  );

  test('Синодальный перевод загружен: 66 книг', () {
    expect(oldTestament(Tradition.orthodox).length, 39);
    expect(oldTestament(Tradition.catholic).length, 39);
    expect(newTestament(Tradition.orthodox).length, 27);
    expect(bookById('ps').chapters, 151);
  });

  test('порядок книг зависит от традиции', () {
    final orthodox = newTestament(Tradition.orthodox).map((b) => b.id).toList();
    expect(orthodox.indexOf('jas'), orthodox.indexOf('acts') + 1);
    final catholic = newTestament(Tradition.catholic).map((b) => b.id).toList();
    expect(catholic.indexOf('rom'), catholic.indexOf('acts') + 1);
  });

  test('нумерация псалмов по Септуагинте', () {
    expect(
      chapterTitle(bookById('ps'), 22, Tradition.orthodox),
      'Псалом 22 (23)',
    );
    expect(
      chapterText('ps', 22, Tradition.orthodox)!.first.text,
      contains('Пастырь мой'),
    );
    expect(
      chapterText('matt', 5, Tradition.catholic)![2].text,
      startsWith('Блаженны нищие духом'),
    );
  });

  test('поиск по тексту', () {
    final hits = Bible.instance.search('Отче наш');
    expect(hits, isNotEmpty);
    expect(hits.first.book, 'matt');
  });

  test('разбиение текста для TTS по предложениям', () {
    expect(TtsService.chunkText('   '), isEmpty);
    final short = TtsService.chunkText('Короткая молитва.');
    expect(short, ['Короткая молитва.']);
    final longText = List.filled(
      20,
      'Господи, помилуй и укрепи сердце моё.',
    ).join(' ');
    final chunks = TtsService.chunkText(longText);
    expect(chunks.length, greaterThan(1));
    expect(chunks.every((c) => c.length <= TtsService.maxChars), isTrue);
  });

  test('безопасный парсинг повреждённых JSON-записей', () {
    final cache = AiCacheEntry.fromJson({
      'q': 123,
      'a': null,
      'at': 'bad-date',
    });
    expect(cache.question, '');
    expect(cache.answer, '');
    final spot = ReadingSpot.fromJson({
      'bookId': null,
      'chapter': 3.0,
      'verse': 5.0,
    });
    expect(spot.bookId, '');
    expect(spot.chapter, 3);
    expect(spot.verse, 5);
    final marks = ChapterMarks.fromJson({
      'h': [1, 'bad', 4.0],
      'b': true,
    });
    expect(marks.highlights, {1, 4});
    expect(marks.bookmarked, isTrue);
    expect(marks.liked, isFalse);
    final session = Session.fromJson({
      'onboarded': 'yes',
      'goals': ['prayer', 123],
      'morningHour': 7.0,
      'readerScale': 1.25,
    });
    expect(session.onboarded, isFalse);
    expect(session.goals, {'prayer'});
    expect(session.morningHour, 7);
    expect(session.readerScale, 1.25);
    final entry = JournalEntry.fromJson({'mood': 99, 'text': 42});
    expect(entry.mood, 4);
    expect(entry.text, '');
    final msg = StoredChatMessage.fromJson({'u': 'no', 't': null, 'f': 1});
    expect(msg.fromUser, isTrue);
    expect(msg.text, '');
    expect(msg.failed, isFalse);
  });

  test('Session сохраняет традицию и язык локально', () {
    const s = Session(tradition: Tradition.orthodox, localeCode: 'en');
    final json = s.toJson();
    expect(json['tradition'], Tradition.orthodox.name);
    expect(json['localeCode'], 'en');
    final restored = Session.fromJson({...json, 'tradition': 'protestant'});
    expect(restored.tradition, Tradition.protestant);
    expect(restored.localeCode, 'en');
  });

  test('распознавание ссылок на Писание в ответе AI', () {
    final refs = parseBibleRefs('Смотри Мф 5:44, а также Пс 22:1 и Рим 8:28.');
    expect(refs.map((r) => r.bookId).toList(), ['matt', 'ps', 'rom']);
    expect(refs.first.chapter, 5);
    expect(refs.first.verse, 44);
  });

  test('SmoothStreamBuffer корректно буферизует и сбрасывает текст', () {
    var updates = 0;
    var doneCalled = false;
    final buf = SmoothStreamBuffer(
      onUpdate: () => updates++,
      onCaughtUp: () => doneCalled = true,
    );
    buf.add('Мир ');
    buf.add('вам.');
    buf.flush();
    expect(buf.visible, 'Мир вам.');
    expect(buf.isCaughtUp, isTrue);
    expect(updates, greaterThan(0));
    expect(doneCalled, isTrue);
    buf.dispose();
  });
}
