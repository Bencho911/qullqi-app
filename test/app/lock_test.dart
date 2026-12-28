import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/privacy_shade.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/account_request.dart';
import 'package:inti/features/auth/presentation/lock_page.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';

import '../helpers/money_flows.dart';
import '../helpers/pump.dart';
import '../helpers/screens/movimientos.dart' show cannotAdd;

void _lock(ProviderContainer c) => c.read(sessionProvider.notifier).lock();
void _unlock(ProviderContainer c) => c.read(sessionProvider.notifier).unlock();

void main() {
  group('Selector de apps', () {
    void go(WidgetTester tester, AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);

    testWidgets('en iPhone los saldos quedan cubiertos', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final container = await pumpApp(tester);
      Finder cover() => find.descendant(
        of: find.byType(PrivacyShade),
        matching: find.byType(IntiMark),
      );
      expect(cover(), findsNothing);
      go(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(cover(), findsOneWidget);
      go(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(cover(), findsNothing);

      // Bloqueada ya no se ve nada: no hace falta otra tapa.
      _lock(container);
      await tester.pumpAndSettle();
      final marks = cover().evaluate().length;
      go(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(cover().evaluate().length, marks);
      go(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('en Android lo hace el sistema', (tester) async {
      await pumpApp(tester);
      go(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('Disponible para gastar'), findsOneWidget);
      expect(find.byType(IntiMark), findsNothing);
      go(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('bloquear tapa la pantalla y al volver está lo escrito', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    unawaited(container.read(routerProvider).push<void>(Routes.addExpense));
    await tester.pumpAndSettle();
    for (final k in ['4', '5', '000']) {
      await tester.tap(find.widgetWithText(NumberPad, k).first);
      await tester.tap(
        find.descendant(of: find.byType(NumberPad), matching: find.text(k)),
      );
    }
    await tester.pumpAndSettle();
    final amount = tester.widget<AmountDisplay>(find.byType(AmountDisplay));
    expect(amount.digits, isNotEmpty);

    _lock(container);
    await tester.pump();
    expect(find.byType(LockPage), findsOneWidget);
    // Ni se ve ni se puede leer lo que hay debajo.
    expect(find.byType(AmountDisplay), findsNothing);

    _unlock(container);
    await tester.pumpAndSettle();
    expect(find.byType(LockPage), findsNothing);
    expect(
      tester.widget<AmountDisplay>(find.byType(AmountDisplay)).digits,
      amount.digits,
    );
  });

  testWidgets('atrás con la app bloqueada no toca lo que está debajo', (
    tester,
  ) async {
    var exits = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') exits++;
        return null;
      },
    );
    final container = await pumpApp(tester);
    final router = container.read(routerProvider);
    unawaited(router.push<void>(Routes.profile));
    await tester.pumpAndSettle();
    _lock(container);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(exits, 1);
    expect(router.state.uri.toString(), Routes.profile);
  });

  testWidgets('bloqueada, Ctrl + Z no deshace lo que quedó debajo', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    var undone = 0;
    final page = tester.element(find.byType(AppPage).first);
    showToast(
      page,
      'Eliminamos la factura F-0042',
      actionLabel: 'Deshacer',
      onAction: () => undone++,
    );
    await tester.pumpAndSettle();
    Future<void> undo() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    _lock(container);
    await tester.pumpAndSettle();
    await undo();
    expect(undone, 0);
    _unlock(container);
    await tester.pumpAndSettle();
    await undo();
    expect(undone, 1);
  });

  testWidgets('lo que falló mientras estaba bloqueada se lee al volver', (
    tester,
  ) async {
    final container = await pumpApp(tester, overrides: [cannotAdd]);
    await push(tester, container, Routes.addExpense);
    await typeAmount(tester, '85400');
    await tester.tap(find.text('Registrar gasto').last);
    await tester.pumpAndSettle();
    expect(find.byType(InlineNotice), findsOneWidget);
    _lock(container);
    await tester.pumpAndSettle();
    // Escribir el PIN no es haberla leído.
    await tester.tap(find.text('7').hitTestable());
    await tester.pumpAndSettle();
    _unlock(container);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No pudimos guardar el gasto').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('al cerrar la sesión no queda a la vista el último aviso', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    showToast(
      tester.element(find.byType(AppPage).first),
      'Ocultamos tu negocio',
      actionLabel: 'Deshacer',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);
    unawaited(container.read(sessionProvider.notifier).signOut());
    await tester.pumpAndSettle();
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('lo que se estaba guardando al cerrarla ya no deja deshacer', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    final saved = Completer<void>();
    var undone = false;
    unawaited(
      removeWithUndo(
        tester.element(find.byType(AppPage).first),
        what: 'el pago a Papelería El Norte',
        remove: () => saved.future,
        restore: () async => undone = true,
      ),
    );
    unawaited(container.read(sessionProvider.notifier).signOut());
    await tester.pumpAndSettle();
    expect(find.text('Crear cuenta'), findsOneWidget);
    saved.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Papelería El Norte'), findsNothing);
    expect(find.text('Deshacer'), findsNothing);
    expect(undone, isFalse);
  });

  testWidgets('ni sale después uno que esperaba a que se cerrara una hoja', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    final page = tester.element(find.byType(AppPage).first);
    unawaited(
      showAppSheet<void>(
        page,
        title: 'Elige una cuenta',
        builder: (_) => const Text('Nequi'),
      ),
    );
    await tester.pumpAndSettle();
    showToast(
      page,
      'Ocultamos tu negocio',
      actionLabel: 'Deshacer',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    unawaited(container.read(sessionProvider.notifier).signOut());
    await tester.pumpAndSettle();
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('lo que se abre estando bloqueada espera debajo', (tester) async {
    final container = await pumpApp(tester, lockOnStart: true);
    expect(find.byType(LockPage), findsOneWidget);
    unawaited(container.read(routerProvider).push<void>(Routes.notifications));
    await tester.pumpAndSettle();
    expect(find.byType(LockPage), findsOneWidget);
    expect(find.text('Avisos'), findsNothing);
    _unlock(container);
    await tester.pumpAndSettle();
    expect(find.text('Avisos'), findsWidgets);
  });

  testWidgets(
    'lo que quedó guardado con la app en el fondo no se abre otra vez '
    'al desbloquear',
    (tester) async {
      final container = await pumpApp(
        tester,
        latency: const Duration(seconds: 1),
      );
      await push(tester, container, Routes.addExpense);
      // Que carguen las cuentas.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await typeAmount(tester, '4200');
      await tester.tap(find.text('Registrar gasto').last);
      await tester.pump(const Duration(milliseconds: 50));
      final go = tester.binding.handleAppLifecycleStateChanged;
      go(AppLifecycleState.inactive);
      go(AppLifecycleState.hidden);
      go(AppLifecycleState.paused);
      // En el fondo no se dibuja: la respuesta llega sin un solo cuadro.
      await tester.binding.delayed(const Duration(seconds: 30));
      expect(manualOf(container).where((t) => t.amount == 4200), hasLength(1));
      go(AppLifecycleState.hidden);
      go(AppLifecycleState.inactive);
      _lock(container);
      go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(LockPage), findsOneWidget);
      _unlock(container);
      await tester.pumpAndSettle();
      expect(container.read(routerProvider).state.uri.toString(), Routes.home);
      expect(find.text('Deshacer'), findsOneWidget);
    },
  );

  testWidgets('bloquearse no deja sin respuesta a quien pidió una cuenta', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    final router = container.read(routerProvider);
    String? answer;
    unawaited(
      router
          .push<String>(Routes.manualAccount, extra: const AccountRequest())
          .then((id) => answer = id),
    );
    await tester.pumpAndSettle();
    _lock(container);
    await tester.pumpAndSettle();
    _unlock(container);
    await tester.pumpAndSettle();
    router.pop('cuenta-nueva');
    await tester.pumpAndSettle();
    expect(answer, 'cuenta-nueva');
  });

  testWidgets('bloquear no borra los recordatorios programados', (
    tester,
  ) async {
    final container = await pumpApp(tester, prefs: {'push_enabled': true});
    expect(container.read(reminderPlanProvider), isNotEmpty);
    _lock(container);
    await tester.pumpAndSettle();
    // `null` es "deja lo programado como está"; una lista vacía lo borraría.
    expect(container.read(reminderPlanProvider), isNull);
    await container.read(sessionProvider.notifier).signOut();
    expect(container.read(reminderPlanProvider), isEmpty);
  });
}
