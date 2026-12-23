import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/biometric_service.dart';
import '../../state/app_state.dart';
import 'lock_screen.dart';

/// Блокировка поверх всего приложения.
///
/// Экран под ней не закрывается, а только скрывается, поэтому после
/// разблокировки человек видит то же место и недописанный текст.
/// Экран помощи `/help-now` доступен и без разблокировки.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  bool _onHelpScreen = false;

  bool get _locked {
    final s = ref.read(sessionProvider);
    return s.onboarded &&
        s.appLock &&
        !ref.read(appUnlockedProvider) &&
        !_onHelpScreen;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.router.routerDelegate.addListener(_routeChanged);
  }

  @override
  void didUpdateWidget(AppLockGate old) {
    super.didUpdateWidget(old);
    if (old.router == widget.router) return;
    old.router.routerDelegate.removeListener(_routeChanged);
    widget.router.routerDelegate.addListener(_routeChanged);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_routeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _routeChanged() {
    final top = widget.router.routerDelegate.currentConfiguration.lastOrNull;
    final onHelp = top?.matchedLocation == '/help-now';
    if (onHelp == _onHelpScreen) return;
    _onHelpScreen = onHelp;
    // Роутер может сообщить о маршруте прямо во время построения экрана.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  /// Кнопка «Назад» на Android не должна закрывать скрытый экран.
  @override
  Future<bool> didPopRoute() async => _locked;

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider.select((s) => s.onboarded && s.appLock));
    ref.watch(appUnlockedProvider);
    final locked = _locked;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Не рисуется, не нажимается и не читается вслух, но живёт.
        Offstage(
          offstage: locked,
          child: ExcludeFocus(excluding: locked, child: widget.child),
        ),
        if (locked) const LockScreen(),
      ],
    );
  }
}
