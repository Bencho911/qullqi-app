import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';

import 'app_screen.dart';

/// Movimientos, registrar, importar, reglas y resúmenes.
final List<AppScreen> transactionScreens = [
  const AppScreen('16-movimientos', Routes.transactions),
  const AppScreen('21-gasto', Routes.addExpense),
  const AppScreen('22-ingreso', Routes.addIncome),
  const AppScreen('24-escanear', Routes.scanReceipt),
  const AppScreen('25-importar-extracto', Routes.importStatement),
  AppScreen(
    '30b-cuenta-movimientos',
    Routes.accountTransactions('bancolombia'),
  ),
  AppScreen('35-movimiento', Routes.transaction('t1')),
  AppScreen('36-movimiento-traslado', Routes.transaction('t7')),
  const AppScreen('37-traslados', Routes.reviewTransfers),
  AppScreen(
    '38-filtros',
    Routes.transactions,
    act: (t) => tapOn(t, find.text('Filtros')),
  ),
  const AppScreen('46-reglas', Routes.rules),
  const AppScreen('47-regla-nueva', Routes.newRule),
  const AppScreen('48-resumenes', Routes.summaries),
  AppScreen(
    '48b-resumen-categoria',
    Routes.categoryExpenses(
      'otros',
      DateTime(2026, 10),
      DateTime(2026, 10, 24),
    ),
  ),
];
