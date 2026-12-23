import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slovo_app/app/theme.dart';
import 'package:slovo_app/core/ai_gate.dart';
import 'package:slovo_app/core/app_actions.dart';
import 'package:slovo_app/core/local_store.dart';

/// То, на что смотрит проверка App Store.
void main() {
  test('письмо без плюсов вместо пробелов', () {
    final uri = mailtoUri('a@b.c', subject: 'Слово: тема', body: 'а б&в');
    expect(uri.toString(), isNot(contains('+')));
    expect(uri.toString(), startsWith('mailto:a@b.c?subject='));
    expect(Uri.decodeComponent(uri.query), 'subject=Слово: тема&body=а б&в');
  });

  testWidgets('микрофон не запрашивается, пока человек его не включил', (
    t,
  ) async {
    final calls = <String>[];
    const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      return false;
    });
    await warmSpeechToText();
    expect(calls, ['has_permission']);
  });

  for (final (code, title) in [
    ('ru', 'Разрешение на AI и озвучку'),
    ('en', 'Permission for AI and voiceover'),
  ]) {
    testWidgets('согласие на AI показано на языке приложения: $code', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final store = (await t.runAsync(LocalStore.open))!;
      await t.pumpWidget(
        ProviderScope(
          overrides: [localStoreProvider.overrideWithValue(store)],
          child: MaterialApp(
            locale: Locale(code),
            supportedLocales: const [Locale('ru'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: ThemeData(extensions: AppTheme.light().extensions.values),
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => ensureAiConsent(context, ref),
                child: const Text('спросить'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('спросить'));
      await t.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      if (code == 'en') {
        final russian = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.textContaining(RegExp('[А-Яа-я]')),
        );
        expect(russian, findsNothing);
      }
    });
  }
}
