import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
