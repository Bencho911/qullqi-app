import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:inti/app/routes.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import 'app_screen.dart';

/// Quien acaba de crear su cuenta: los repositorios, sin la demostración.
final Override newcomer = demoDataProvider.overrideWithValue(false);

/// Efectivo anotado a mano. Quien lo crea en cero queda en rojo con su primer
/// gasto.
Account cash(int balance, {Ownership ownership = Ownership.personal}) =>
    Account(
      id: 'manual-0',
      institution: 'Efectivo',
      kind: AccountKind.cash,
      last4: '',
      ownership: ownership,
      balance: balance,
      status: ConnectionStatus.manual,
      lastSync: DateTime(2026, 10, 24),
    );

/// El primer gasto de alguien, y nada más.
Transaction firstExpense(int amount) => Transaction(
  id: 'gasto-1',
  title: 'Gasto en efectivo',
  amount: amount,
  kind: TransactionKind.expense,
  accountId: 'manual-0',
  categoryId: Categories.other.id,
  ownership: Ownership.personal,
  date: DateTime(2026, 10, 24, 9),
  source: TransactionSource.manual,
);

Override _transactions(List<Transaction> all) =>
    transactionsProvider.overrideWith((ref) => Stream.value(all));

/// Hilo por pagar: el único dato de un negocio que empieza.
final Override _oneBill = billsProvider.overrideWith(
  (ref) => Stream.value([
    Bill(
      id: 'pago-1',
      supplier: 'Hilos El Carretel',
      concept: 'Hilo',
      amount: 40000,
      due: DateTime(2026, 11, 5),
      categoryId: Categories.other.id,
    ),
  ]),
);

final Override _oneInvoice = invoicesProvider.overrideWith(
  (ref) => Stream.value([
    Invoice(
      id: 'cobro-1',
      client: 'Panadería Sol',
      number: 'F-0001',
      base: 600000,
      chargesIva: true,
      issued: DateTime(2026, 10, 20),
      due: DateTime(2026, 10, 27),
    ),
  ]),
);

final Override _oneGoal = goalsProvider.overrideWith(
  (ref) => Stream.value([
    Goal(
      id: 'meta-1',
      name: 'Una bicicleta',
      target: 900000,
      ownership: Ownership.personal,
      contributions: [
        Contribution(amount: 100000, date: DateTime(2026, 10, 24)),
      ],
    ),
  ]),
);

final List<Override> _inRed = [
  newcomer,
  accountsAre(() => Stream.value([cash(-25000)])),
  _transactions([firstExpense(25000)]),
];

final List<Override> _inRedAndOwing = [
  newcomer,
  accountsAre(
    () => Stream.value([cash(-600000, ownership: Ownership.business)]),
  ),
  _oneBill,
];

/// Los primeros días, con un dato o ninguno. Aquí las cifras son cero, faltan o
/// están solas, y es cuando la persona decide si se queda.
final List<AppScreen> firstDaysScreens = [
  AppScreen('100-nueva-inicio', Routes.home, overrides: [newcomer]),
  AppScreen(
    '100b-nueva-inicio-primer-gasto',
    Routes.home,
    overrides: [
      newcomer,
      accountsAre(() => Stream.value([cash(75000)])),
      _transactions([firstExpense(25000)]),
    ],
  ),
  AppScreen('100c-nueva-inicio-en-rojo', Routes.home, overrides: _inRed),
  AppScreen(
    '100d-nueva-inicio-en-rojo-y-debe',
    Routes.home,
    overrides: _inRedAndOwing,
  ),
  AppScreen(
    '100e-nueva-inicio-solo-negocio',
    Routes.home,
    overrides: [newcomer, _oneInvoice, _oneBill],
  ),
  AppScreen('101-nueva-movimientos', Routes.transactions, overrides: _inRed),
  AppScreen('102-nueva-pagos-en-rojo', Routes.payments, overrides: _inRed),
  AppScreen(
    '102b-nueva-pagos-en-rojo-y-debe',
    Routes.payments,
    overrides: _inRedAndOwing,
  ),
  AppScreen(
    '102c-nueva-pagos-sin-cuentas',
    Routes.payments,
    overrides: [newcomer, _oneBill],
  ),
  AppScreen('103-nueva-presupuestos', Routes.budgets, overrides: _inRed),
  AppScreen(
    '104-nueva-metas-sin-cuentas',
    Routes.goals,
    overrides: [newcomer, _oneGoal],
  ),
  AppScreen('105-nueva-cuentas-en-rojo', Routes.accounts, overrides: _inRed),
  AppScreen(
    '105b-nueva-cuenta-en-rojo',
    Routes.account('manual-0'),
    overrides: _inRed,
  ),
  AppScreen('106-nueva-resumen', Routes.summaries, overrides: _inRed),
  AppScreen('107-nueva-patrimonio', Routes.netWorth, overrides: _inRed),
  AppScreen('108-nueva-avisos', Routes.notifications, overrides: _inRed),
  AppScreen(
    '109-nueva-negocio',
    Routes.businessHub,
    overrides: [newcomer, _oneInvoice, _oneBill],
  ),
];
