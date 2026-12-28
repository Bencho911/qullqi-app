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
import 'package:inti/features/auth/presentation/lock_page.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';

import '../helpers/pump.dart';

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
