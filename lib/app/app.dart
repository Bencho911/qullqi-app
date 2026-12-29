import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/app/lock_gate.dart';
import 'package:inti/app/privacy_shade.dart';
import 'package:inti/app/quick_actions_service.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shortcuts.dart';
import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/clock/colombia.dart';
import 'package:inti/core/feel/focus_in_view.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/feel/motion_scope.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/phone/phone_theme.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:inti/core/widgets/toast.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/bank_notices/data/bank_notice_reader.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/reminders/domain/reminders.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';

/// Tiempo en segundo plano tras el cual la app pide desbloquear.
const Duration lockAfter = Duration(minutes: 1);

class IntiApp extends ConsumerStatefulWidget {
  const IntiApp({super.key});

  @override
  ConsumerState<IntiApp> createState() => _IntiAppState();
}

class _IntiAppState extends ConsumerState<IntiApp> with WidgetsBindingObserver {
  late final AppLifecycleListener _lifecycle;
  DateTime? _hiddenAt;

  /// Refresca la fecha de hoy al pasar la medianoche con la app abierta.
  Timer? _midnight;

  /// Firma de lo último programado, para no reprogramar lo mismo.
  String? _lastPlan;

  final _toasts = GlobalKey<ScaffoldMessengerState>();

  late final StreamSubscription<int> _delivered;

  @override
  void initState() {
    super.initState();
    // Se registra antes que el router: así un enlace que llega con la app
    // abierta pasa primero por aquí (ver [didPushRouteInformation]).
    WidgetsBinding.instance.addObserver(this);
    // Lee si la persona apagó la vibración: si solo se leyera en el Perfil, la
    // app volvería a vibrar cada vez que se abre.
    ref.read(hapticsEnabledProvider);
    allowToastActions(
      allowed: ref.read(sessionProvider).status != SessionStatus.signedOut,
    );
    // Al salir de la app se anota la hora; al volver después de [lockAfter]
    // se bloquea (protege la plata si alguien toma el teléfono).
    _lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onResume: () {
        _refreshToday();
        // Mientras no estaba al frente pudo cambiar en otro teléfono, o pudo
        // llegar un aviso del banco.
        ref.read(sessionProvider.notifier).catchUp();
        unawaited(_openPendingShortcut());
      },
      onShow: () {
        final hidden = _hiddenAt;
        _hiddenAt = null;
        if (hidden != null && DateTime.now().difference(hidden) > lockAfter) {
          ref.read(sessionProvider.notifier).lock();
        }
      },
    );

    // El lector entregó avisos del banco: ya pueden ser movimientos. No es un
    // proveedor: quien entra espera a que todos traigan algo, y este
    // puede pasar
    // días callado.
    _delivered = ref
        .read(bankNoticeReaderProvider)
        .delivered
        .listen((_) => ref.read(sessionProvider.notifier).catchUp());

    // Lo que ven los widgets sigue a lo que ve la persona.
    ref
      ..listenManual(widgetSnapshotProvider, (_, next) {
        if (next == null) return;
        unawaited(ref.read(widgetBridgeProvider).publish(next));
      }, fireImmediately: true)
      // Sin sesión abierta los widgets no muestran nada.
      ..listenManual(sessionProvider, (_, next) {
        if (next.status != SessionStatus.unlocked) {
          unawaited(ref.read(widgetBridgeProvider).clear());
        }
        // Ni queda a la vista el último aviso, con su "Deshacer".
        final out = next.status == SessionStatus.signedOut;
        if (out) dropToasts(_toasts.currentState);
        allowToastActions(allowed: !out);
        if (next.closedFor case final email?) _enterAgain(email);
      })
      ..listenManual(onlineProvider, (before, online) {
        if (online && before == false) {
          ref.read(sessionProvider.notifier).catchUp();
        }
      })
      ..listenManual(reminderPlanProvider, (_, plan) {
        if (plan == null) return;
        // Con el texto adentro: si cambia cuánto se debe, el aviso también.
        final signature = [
          for (final r in plan) '${r.id}@${r.when}${r.payload}',
        ].join(',');
        if (signature == _lastPlan) return;
        _lastPlan = signature;
        _programming = _programming.then((_) => _program(plan, signature));
      }, fireImmediately: true);

    // Al pasar de la demostración al servidor, el widget se pudo quedar con las
    // cifras inventadas.
    if (ref.read(apiBaseUrlProvider) != null &&
        ref.read(sessionProvider).status == SessionStatus.signedOut) {
      unawaited(ref.read(widgetBridgeProvider).clear());
    }

    _scheduleMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_bootNative());
      unawaited(_resumeSignUp());
    });
  }

  /// La sesión se cerró desde afuera: queda listo para entrar otra vez, con el
  /// correo ya escrito. El por qué lo dice esa pantalla.
  void _enterAgain(String email) {
    ref.read(accessDraftProvider.notifier).keepEmail(email);
    final router = ref.read(routerProvider)..go(Routes.welcome);
    unawaited(router.push<void>(Routes.signIn));
  }

  /// Quien salió a buscar el código en su correo, y mientras tanto el teléfono
  /// cerró Inti, vuelve al paso donde iba.
  Future<void> _resumeSignUp() async {
    bool outside() =>
        mounted && ref.read(sessionProvider).status == SessionStatus.signedOut;
    if (!outside()) return;
    final draft = await ref.read(authRepositoryProvider).waitingSignUp();
    if (draft == null || !outside()) return;
    ref.read(accessDraftProvider.notifier)
      ..keepName(draft.name)
      ..keepEmail(draft.email)
      ..keepPhone(draft.phone)
      ..keepBusiness(on: draft.hasBusiness);
    final router = ref.read(routerProvider);
    unawaited(router.push<void>(Routes.signUp));
    unawaited(router.push<void>(Routes.signUpPhone));
    unawaited(router.push<void>(Routes.signUpCode, extra: draft.phone));
  }

  /// Uno a la vez: dos cambios seguidos dejarían programados unos de cada plan.
  Future<void> _programming = Future.value();

  /// Deja programados los recordatorios. Si el teléfono no pudo, se intenta
  /// otra vez al volver a la app: sin olvidarlos, parecerían ya programados.
  Future<void> _program(List<Reminder> plan, String signature) async {
    // Mientras esperaba llegó otro plan: solo vale el último.
    if (!mounted || _lastPlan != signature) return;
    // El plan se arma con la hora en que se abrió la app. Lo que tocaba desde
    // entonces ya sonó: el teléfono no lo acepta, y se perdería lo que sigue.
    final now = ref.read(clockProvider)();
    // El teléfono programa por instantes. Con el servidor, la hora del plan es
    // la de Colombia y no la del teléfono.
    final withServer = ref.read(apiBaseUrlProvider) != null;
    try {
      await ref.read(localNotifierProvider).replaceAll([
        for (final r in plan)
          if (r.when.isAfter(now))
            if (withServer) r.movedTo(instantOf(r.when)) else r,
      ]);
    } on Object catch (e, s) {
      if (_lastPlan == signature) _lastPlan = null;
      debugPrint('No se pudieron programar los avisos: $e\n$s');
    }
  }

  void _refreshToday() {
    ref.read(nowProvider.notifier).refresh();
    _scheduleMidnight();
  }

  void _scheduleMidnight() {
    final now = ref.read(clockProvider)();
    _midnight?.cancel();
    _midnight = Timer(
      DateTime(now.year, now.month, now.day + 1, 0, 0, 1).difference(now),
      _refreshToday,
    );
  }

  /// Abre algo pedido desde fuera de la app. Sin sesión no hay a dónde ir; si
  /// está bloqueada, la pantalla queda lista debajo del bloqueo.
  void _open(String? route) {
    if (route == null || !mounted) return;
    if (ref.read(sessionProvider).status == SessionStatus.signedOut) return;
    unawaited(openFromOutside(ref.read(routerProvider), route));
  }

  /// Un enlace (`inti:///…`) con la app ya abierta. El router reemplazaría todo
  /// lo que hay; así se abre encima, sin borrar lo que se estaba escribiendo.
  @override
  Future<bool> didPushRouteInformation(RouteInformation info) async {
    if (ref.read(sessionProvider).status == SessionStatus.signedOut) {
      return false;
    }
    _open(AppShortcuts.routeOf(info.uri));
    return true;
  }

  /// Prepara lo que depende del teléfono: notificaciones, atajos del ícono
  /// y atajos pendientes de Siri. Cada cosa por su lado: si los avisos fallan,
  /// los atajos siguen.
  Future<void> _bootNative() async {
    // Sin esperarla: si el teléfono no contesta, los avisos y los atajos no se
    // pueden quedar sin preparar.
    unawaited(
      _tryNative(
        () =>
            ref.read(phoneThemeProvider).remember(ref.read(themeModeProvider)),
      ),
    );
    await _tryNative(() => ref.read(localNotifierProvider).init(onOpen: _open));
    if (!mounted) return;
    await _tryNative(
      () => ref
          .read(quickActionsProvider)
          .init((id) => _open(AppShortcuts.routeFor(id))),
    );
    if (!mounted) return;
    await _openPendingShortcut();
  }

  Future<void> _tryNative(Future<void> Function() prepare) async {
    try {
      await prepare();
    } on Object catch (e, s) {
      // Sin soporte en esta plataforma, o algo mal armado: la app funciona
      // igual, pero en desarrollo hay que enterarse.
      debugPrint('No se pudo preparar: $e\n$s');
    }
  }

  /// Siri y la app Atajos dejan anotado qué abrir; aquí se lee y se abre.
  Future<void> _openPendingShortcut() async {
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      await prefs.reload();
    } on Object {
      return;
    }
    final id = prefs.getString(pendingShortcutKey);
    if (id == null) return;
    await prefs.remove(pendingShortcutKey);
    _open(AppShortcuts.routeFor(id));
  }

  @override
  void dispose() {
    unawaited(_delivered.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Inti',
      scaffoldMessengerKey: _toasts,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      locale: const Locale('es', 'CO'),
      supportedLocales: const [Locale('es', 'CO')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => MotionScope(
        child: FocusInView(
          child: PrivacyShade(child: LockGate(child: child!)),
        ),
      ),
    );
  }
}
