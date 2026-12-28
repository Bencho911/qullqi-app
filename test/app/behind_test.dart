import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';

import '../helpers/actions.dart';
import '../helpers/money_flows.dart';
import '../helpers/pump.dart';

/// Un banco que dejó de actualizarse se dice donde están las cifras a las que
/// les falta lo suyo: un $0 no quiere decir que no se haya gastado.
void main() {
  /// Las cuentas de prueba, con el permiso de [ids] vencido desde [day].
  Future<List<Account>> expired(Set<String> ids, DateTime day) async => [
    for (final a in await MockAccountsRepository(
      now: () => testNow,
      latency: Duration.zero,
    ).watch().first)
      if (ids.contains(a.id))
        a.copyWith(status: ConnectionStatus.needsReconnect, lastSync: day)
      else if (a.status == ConnectionStatus.needsReconnect)
        a.copyWith(status: ConnectionStatus.connected)
      else
        a,
  ];

  for (final (route, id, name) in [
    (Routes.transactions, 'bancolombia', 'Bancolombia'),
    (Routes.summaries, 'bancolombia', 'Bancolombia'),
    (Routes.budgets, 'bancolombia', 'Bancolombia'),
    (Routes.budget('b-mercado'), 'bancolombia', 'Bancolombia'),
    (Routes.businessHub, 'davivienda', 'Davivienda'),
    (Routes.invoices, 'davivienda', 'Davivienda'),
    (Routes.accountant, 'davivienda', 'Davivienda'),
  ]) {
    testWidgets(route, (tester) async {
      Future<void> open(DateTime day) async {
        final accounts = (await tester.runAsync(() => expired({id}, day)))!;
        final container = await pumpApp(
          tester,
          overrides: [
            accountsProvider.overrideWith((_) => Stream.value(accounts)),
          ],
        );
        container.read(routerProvider).go(route);
        await tester.pumpAndSettle();
      }

      final behind = find.text('$name no se actualiza desde el 10 de octubre');
      // Por un par de días no se dice en todas partes.
      await open(DateTime(2026, 10, 22, 9));
      expect(find.textContaining('no se actualiza desde'), findsNothing);
      await open(DateTime(2026, 10, 10, 9));
      expect(behind, findsOneWidget);
      await tapText(tester, 'Reconectar');
      expect(find.text('Reconectar $name'), findsWidgets);
    });
  }

  testWidgets('si son varias, lleva a verlas', (tester) async {
    final accounts = (await tester.runAsync(
      () => expired({'bancolombia', 'nequi'}, DateTime(2026, 10, 10)),
    ))!;
    final container = await pumpApp(
      tester,
      overrides: [accountsProvider.overrideWith((_) => Stream.value(accounts))],
    );
    await push(tester, container, Routes.summaries);
    expect(
      find.text('2 de tus cuentas no se están actualizando'),
      findsOneWidget,
    );
    await tapText(tester, 'Ver tus cuentas');
    expect(container.read(routerProvider).state.uri.path, Routes.accounts);
  });
}
