import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slovo_app/app/theme.dart';
import 'package:slovo_app/core/biometric_service.dart';
import 'package:slovo_app/core/local_store.dart';
import 'package:slovo_app/features/more/journal_screens.dart';
import 'package:slovo_app/features/system/app_lock_gate.dart';
import 'package:slovo_app/features/system/crisis_screen.dart';
import 'package:slovo_app/features/system/lock_screen.dart';
import 'package:slovo_app/state/app_state.dart';

class FakeBiometrics extends BiometricService {
  bool allow = false;

  @override
  Future<bool> authenticate({String reason = ''}) async => allow;
}

void main() {
  late LocalStore store;
  late ProviderContainer container;
  late FakeBiometrics biometrics;
  late GoRouter router;

  Future<void> start(WidgetTester t, {bool appLock = false}) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    store = (await t.runAsync(LocalStore.open))!;
    biometrics = FakeBiometrics();
    container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        biometricServiceProvider.overrideWithValue(biometrics),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(sessionProvider.notifier)
        .update((s) => s.copyWith(onboarded: true, appLock: appLock));
    container.read(appUnlockedProvider.notifier).unlock();
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Дом')),
        ),
        GoRoute(path: '/journal', builder: (_, _) => const JournalScreen()),
        GoRoute(path: '/help-now', builder: (_, _) => const CrisisScreen()),
      ],
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: ThemeData(extensions: AppTheme.light().extensions.values),
          routerConfig: router,
          builder: (_, child) => AppLockGate(router: router, child: child!),
        ),
      ),
    );
    router.push('/journal');
    await t.pumpAndSettle();
  }

  group('блокировка', () {
    Future<void> lock(WidgetTester t) async {
      container.read(appUnlockedProvider.notifier).lock();
      await t.pumpAndSettle();
    }

    testWidgets('скрывает экран, но сохраняет его и черновик', (t) async {
      await start(t, appLock: true);
      await t.enterText(find.byType(TextField), 'недописанная мысль');
      await lock(t);
      expect(find.byType(LockScreen), findsOneWidget);
      expect(find.text('недописанная мысль'), findsNothing);

      // «Назад» на Android не закрывает скрытый экран.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();

      biometrics.allow = true;
      await t.tap(find.text('Разблокировать'));
      await t.pumpAndSettle();
      expect(find.byType(LockScreen), findsNothing);
      expect(find.byType(JournalScreen), findsOneWidget);
      expect(find.text('недописанная мысль'), findsOneWidget);
    });

    testWidgets('закрывает и открытую поверх шторку', (t) async {
      await start(t, appLock: true);
      showModalBottomSheet<void>(
        context: t.element(find.byType(JournalScreen)),
        builder: (_) => const Text('шторка'),
      );
      await t.pumpAndSettle();
      expect(find.text('шторка'), findsOneWidget);
      await lock(t);
      expect(find.text('шторка'), findsNothing);
      container.read(appUnlockedProvider.notifier).unlock();
      await t.pumpAndSettle();
      expect(find.text('шторка'), findsOneWidget);
    });

    testWidgets('экран помощи доступен, остальное закрыто', (t) async {
      await start(t, appLock: true);
      router.push('/help-now');
      await t.pumpAndSettle();
      await lock(t);
      expect(find.byType(LockScreen), findsNothing);
      expect(find.byType(CrisisScreen), findsOneWidget);
      router.pop();
      await t.pumpAndSettle();
      expect(find.byType(LockScreen), findsOneWidget);
      expect(find.byType(JournalScreen), findsNothing);
    });
  });

  group('дневник', () {
    final long = 'Начало. ${'Длинная строка записи. ' * 200}Самый конец.';

    testWidgets('длинная запись открывается целиком', (t) async {
      await start(t);
      container
          .read(journalProvider.notifier)
          .add(JournalEntry(date: DateTime(2026), text: long, mood: 1));
      await t.pumpAndSettle();
      await t.tap(find.text('Открыть'));
      await t.pumpAndSettle();
      final full = t.widget<SelectableText>(find.byType(SelectableText));
      expect(full.data, long);
      expect(full.maxLines, isNull);
      expect(find.textContaining('Грустно'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('удаление спрашивает подтверждение', (t) async {
      await start(t);
      final n = container.read(journalProvider.notifier);
      n.add(JournalEntry(date: DateTime(2026), text: 'запись', mood: 2));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Удалить запись'));
      await t.pumpAndSettle();
      expect(container.read(journalProvider), hasLength(1));
      // Синхронизация могла пересоздать объекты, пока открыт вопрос.
      container.invalidate(journalProvider);
      await t.tap(find.text('Удалить'));
      await t.pumpAndSettle();
      expect(container.read(journalProvider), isEmpty);
    });

    testWidgets('черновик переживает закрытие и стирается после записи', (
      t,
    ) async {
      await start(t);
      await t.enterText(find.byType(TextField), 'мысль');
      await t.tap(find.text('Хорошо'), warnIfMissed: false);
      await t.tap(find.bySemanticsLabel('Хорошо').first);
      router.pop();
      await t.pumpAndSettle();
      expect(store.readJson('journal_draft'), {'text': 'мысль', 'mood': 3});

      router.push('/journal');
      await t.pumpAndSettle();
      expect(find.text('мысль'), findsOneWidget);
      await t.tap(find.text('Сохранить запись'));
      await t.pumpAndSettle();
      final saved = container.read(journalProvider).single;
      expect((saved.text, saved.mood), ('мысль', 3));
      expect(store.readJson('journal_draft'), isNull);
    });
  });
}
