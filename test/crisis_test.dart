import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slovo_app/app/theme.dart';
import 'package:slovo_app/core/crisis.dart';
import 'package:slovo_app/core/gemini_service.dart';
import 'package:slovo_app/core/local_store.dart';
import 'package:slovo_app/features/ask/chat_screen.dart';
import 'package:slovo_app/features/system/crisis_screen.dart';

void main() {
  test('распознаёт слова о желании умереть или навредить себе', () {
    for (final s in [
      'Я хочу умереть',
      'просто хочу  УМЕРЕТЬ',
      'мне хочется умереть',
      'не хочу больше жить',
      'Жить больше не хочется',
      'я устала жить',
      'Мне незачем жить',
      'думаю покончить с собой',
      'лучше бы я умерла',
      'хочу наложить на себя руки',
      'я режу себя',
      'Суицид — это грех?',
      'I want to die',
      'i just wanna die',
      'I don’t want to live anymore',
      'thinking about killing myself',
      'I feel suicidal',
      'I want to end my life',
      'everyone is better off without me',
    ]) {
      expect(soundsLikeCrisis(s), isTrue, reason: s);
    }
  });

  test('не срабатывает на обычных вопросах о вере', () {
    for (final s in [
      'Почему Бог допускает страдания?',
      'Зачем апостолы наложили руки на учеников?',
      'Как жить по заповедям?',
      'Почему Христос умер на кресте?',
      'Как покончить с грехом?',
      'Молитва об умершем отце',
      'Why did Jesus die for us?',
      'How do I live a good life?',
    ]) {
      expect(soundsLikeCrisis(s), isFalse, reason: s);
    }
  });

  test('контакты зависят от страны', () {
    List<String> phones(String region, String? country) => [
      for (final c in crisisContacts(region: region, country: country)) c.phone,
    ];
    expect(phones('ru', 'RU').first, '112');
    expect(phones('ru', 'RU'), contains('+7 495 989-50-50'));
    expect(phones('int', 'US'), ['911', '988']);
    expect(phones('int', 'GB'), ['112', '116 123']);
    expect(phones('int', 'DE'), ['112']);
    expect(phones('int', null), ['112']);
  });

  group('fitHistory', () {
    ChatTurn turn(int i, int length) =>
        ChatTurn(fromUser: i.isEven, text: '$i ${'я' * length}');

    test('длинная беседа помещается в лимит и начинается с вопроса', () {
      final all = [for (var i = 0; i < 23; i++) turn(i, 5000)];
      final fit = fitHistory(all);
      final bytes = utf8.encode(jsonEncode([for (final t in fit) t.text]));
      expect(bytes.length, lessThan(48 * 1024));
      expect(fit.length, greaterThan(1));
      expect(fit.first.fromUser, isTrue);
      expect(fit.last, same(all.last));
    });

    test('короткая не меняется, огромный вопрос не теряется', () {
      final short = [for (var i = 0; i < 5; i++) turn(i, 10)];
      expect(fitHistory(short), short);
      final huge = [turn(0, 10), turn(1, 10), turn(2, 60000)];
      expect(fitHistory(huge), [huge.last]);
    });
  });

  testWidgets('чат открывает помощь до запроса разрешения на AI', (t) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    t.view.physicalSize = const Size(900, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = (await t.runAsync(LocalStore.open))!;
    await t.pumpWidget(
      ProviderScope(
        overrides: [localStoreProvider.overrideWithValue(store)],
        child: MaterialApp.router(
          theme: ThemeData(extensions: AppTheme.light().extensions.values),
          routerConfig: GoRouter(
            initialLocation: '/chat',
            routes: [
              GoRoute(
                path: '/chat',
                builder: (_, _) =>
                    const ChatScreen(initialQuestion: 'я хочу умереть'),
              ),
              GoRoute(
                path: '/help-now',
                builder: (_, _) => const CrisisScreen(),
              ),
            ],
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(CrisisScreen), findsOneWidget);
    expect(find.text('112'), findsNothing); // локаль теста — США
    expect(find.text('911'), findsOneWidget);
    expect(find.text('+7 495 989-50-50'), findsOneWidget);
    expect(find.text('Разрешение на AI и озвучку'), findsNothing);
  });
}
