import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/money/currency.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';

const _tall = Size(390, 1500);

/// "Cuenta a mano", con una de ahorros en dólares a medio escribir.
Future<ProviderContainer> _dollars(WidgetTester tester) async {
  final container = await openAt(tester, Routes.manualAccount, size: _tall);
  await tapText(tester, 'Ahorros');
  await writeIn(tester, '¿Cómo la llamas?', 'Ahorros EE. UU.');
  await tapText(tester, 'Dólares');
  return container;
}

String _amount(WidgetTester tester) => tester
    .widget<EditableText>(find.byType(EditableText).at(1))
    .controller
    .text;

void main() {
  testWidgets('los centavos llegan a la cuenta y se ven', (tester) async {
    final container = await _dollars(tester);
    await writeIn(tester, '¿Cuánto hay hoy?', '300,50');
    expect(
      find.text(r'Son $1.232.050, al cambio de referencia de $4.100.'),
      findsOneWidget,
    );
    await tapText(tester, 'Agregar cuenta');
    final a = accountOf(container, 'manual-0');
    expect(a.currency, Currency.usd);
    expect(a.balance, 1232050);
    expect(a.foreignBalance, 300.5);
    expect(find.text(r'USD 300,50, a $4.100 cada uno.'), findsOneWidget);

    container.read(routerProvider).go(Routes.accounts);
    await tester.pumpAndSettle();
    expect(find.text('Ahorros, USD 300,50, la llevas tú'), findsOneWidget);
  });

  testWidgets('sin centavos no los inventa', (tester) async {
    final container = await _dollars(tester);
    await writeIn(tester, '¿Cuánto hay hoy?', '1300');
    await tapText(tester, 'Agregar cuenta');
    expect(accountOf(container, 'manual-0').balance, 5330000);
    expect(find.text(r'USD 1.300, a $4.100 cada uno.'), findsOneWidget);
  });

  testWidgets('al cambiar de moneda se guarda lo que se ve', (tester) async {
    final container = await _dollars(tester);
    await writeIn(tester, '¿Cuánto hay hoy?', '300,50');
    await tapText(tester, 'Euros');
    expect(_amount(tester), '300,50');
    expect(
      find.text(r'Son $1.337.225, al cambio de referencia de $4.450.'),
      findsOneWidget,
    );
    // Los pesos van sin centavos.
    await tapText(tester, 'Pesos');
    expect(_amount(tester), '300');
    await tapText(tester, 'Agregar cuenta');
    expect(accountOf(container, 'manual-0').balance, 300);
  });
}
