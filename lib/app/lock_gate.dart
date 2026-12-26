import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/features/auth/presentation/lock_page.dart';

/// Tapa la app mientras está bloqueada.
///
/// No es una ruta: lo que la persona hacía (un gasto a medio escribir, la
/// pantalla que abrió un aviso) sigue debajo, sin verse ni leerse, y vuelve
/// tal cual al desbloquear.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigator = GlobalKey(debugLabel: 'lock');

  /// Lo último que dijo la app sobre si "atrás" tiene a dónde volver.
  bool _appHandlesBack = false;

  bool get _locked => ref.read(sessionProvider).status == SessionStatus.locked;

  @override
  void initState() {
    super.initState();
    // Se registra antes que el router: mientras está bloqueada, "atrás" le
    // llega primero a esta capa.
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(sessionProvider.select((s) => s.status), (before, now) {
      if (now == SessionStatus.locked) {
        FocusManager.instance.primaryFocus?.unfocus();
      } else if (before == SessionStatus.locked) {
        unawaited(SystemNavigator.setFrameworkHandlesBack(_appHandlesBack));
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// "Atrás" en Android cierra lo que esté abierto sobre el bloqueo o sale de
  /// la app. Nunca recorre las pantallas tapadas.
  @override
  Future<bool> didPopRoute() async {
    if (!_locked) return false;
    final closed = await _navigator.currentState?.maybePop() ?? false;
    if (!closed) await SystemNavigator.pop();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(
      sessionProvider.select((s) => s.status == SessionStatus.locked),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<NavigationNotification>(
          onNotification: (n) {
            _appHandlesBack = n.canHandlePop;
            return locked;
          },
          child: Offstage(
            offstage: locked,
            child: TickerMode(
              enabled: !locked,
              child: ExcludeFocus(excluding: locked, child: widget.child),
            ),
          ),
        ),
        IgnorePointer(
          ignoring: !locked,
          child: AnimatedSwitcher(
            // Tapa al instante (es privacidad) y se retira con un fundido.
            duration: Duration.zero,
            reverseDuration: AppMotion.of(context, AppMotion.standard),
            child: locked
                // El gesto de volver de Android no llega por [didPopRoute]: el
                // sistema se lo entrega a la app si ella dice que lo atiende.
                // Bloqueada nunca lo dice, ni con una hoja abierta encima: si
                // no, el gesto iría cerrando las pantallas tapadas.
                ? NotificationListener<NavigationNotification>(
                    onNotification: (_) {
                      unawaited(SystemNavigator.setFrameworkHandlesBack(false));
                      return true;
                    },
                    child: HeroControllerScope.none(
                      child: ScaffoldMessenger(
                        child: Navigator(
                          key: _navigator,
                          onGenerateRoute: (_) => MaterialPageRoute<void>(
                            builder: (_) => const LockPage(),
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}
