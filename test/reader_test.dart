import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slovo_app/app/theme.dart';
import 'package:slovo_app/core/local_store.dart';
import 'package:slovo_app/data/mock_data.dart';
import 'package:slovo_app/features/bible/reader_screen.dart';
import 'package:slovo_app/state/app_state.dart';

void main() {
  setUpAll(
    () =>
        Bible.loadFromBytes(File('assets/bible_ru.json.gz').readAsBytesSync()),
  );

  for (final (book, chapter, verse) in [
    ('matt', 5, 1),
    ('matt', 5, 44),
    ('ps', 118, 100),
    ('ps', 118, 176),
  ]) {
    testWidgets('$book $chapter:$verse открывается на нужном стихе', (t) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      t.view.physicalSize = const Size(
        600,
        844,
      ); // тестовый шрифт шире настоящего
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = (await t.runAsync(LocalStore.open))!;
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: ThemeData(extensions: AppTheme.light().extensions.values),
            routerConfig: GoRouter(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) => ReaderScreen(
                    bookId: book,
                    chapter: chapter,
                    verse: verse,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));

      final target = find.textContaining(RegExp('^$verse '));
      expect(target, findsOneWidget);
      final list = t.getRect(find.byType(ListView));
      final rect = t.getRect(target);
      expect(rect.top, inInclusiveRange(list.top, list.bottom));

      // Повторное открытие без прокрутки не сдвигает «Продолжить чтение».
      expect(container.read(readingProgressProvider)[book]!.verse, verse);
    });
  }
}
