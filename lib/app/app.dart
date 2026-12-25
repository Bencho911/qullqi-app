import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/lock_gate.dart';
import 'package:inti/app/privacy_shade.dart';
import 'package:inti/app/quick_actions_service.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/shortcuts.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/motion_scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';

/// Tiempo en segundo plano tras el cual la app pide desbloquear.
const Duration lockAfter = Duration(minutes: 1);

class IntiApp extends ConsumerStatefulWidget {
  const IntiApp({super.key});

  @override
  ConsumerState<IntiApp> createState() => _IntiAppState();
}

class _IntiAppState extends ConsumerState<IntiApp> {
  late final AppLifecycleListener _lifecycle;
  DateTime? _hiddenAt;

  /// Refresca la fecha de hoy al pasar la medianoche con la app abierta.
  Timer? _midnight;

  /// Firma de lo último programado, para no reprogramar lo mismo.
  String? _lastPlan;

  @override
  void initState() {
    super.initState();
    // Al salir de la app se anota la hora; al volver después de [lockAfter]
    // se bloquea (protege la plata si alguien toma el teléfono).
    _lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onResume: () {
        _refreshToday();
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
      })
      ..listenManual(reminderPlanProvider, (_, plan) {
        if (plan == null) return;
        final signature = [for (final r in plan) '${r.id}@${r.when}'].join(',');
        if (signature == _lastPlan) return;
        _lastPlan = signature;
        unawaited(ref.read(localNotifierProvider).replaceAll(plan));
      }, fireImmediately: true);

    _scheduleMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootNative());
  }

  void _refreshToday() {
    ref.read(nowProvider.notifier).refresh();
    _scheduleMidnight();
  }

  void _scheduleMidnight() {
    final now = DateTime.now();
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
    openFromOutside(ref.read(routerProvider), route);
  }

  /// Prepara lo que depende del teléfono: notificaciones, atajos del ícono
  /// y atajos pendientes de Siri.
  Future<void> _bootNative() async {
    try {
      await ref.read(localNotifierProvider).init(onOpen: _open);
      await ref
          .read(quickActionsProvider)
          .init((id) => _open(AppShortcuts.routeFor(id)));
    } on Object {
      // Sin soporte en esta plataforma: la app funciona igual.
    }
    await _openPendingShortcut();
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
    _midnight?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Inti',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      locale: const Locale('es', 'CO'),
      supportedLocales: const [Locale('es', 'CO')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => MotionScope(
        child: PrivacyShade(child: LockGate(child: child!)),
      ),
    );
  }
}
