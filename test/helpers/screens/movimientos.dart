import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/add/data/receipt_reader.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../actions.dart';
import '../pump.dart';
import 'app_screen.dart';

/// Bancolombia lleva dos semanas sin actualizarse.
final Override _bankBehind = accountsAre(
  () => MockAccountsRepository(now: () => testNow, latency: Duration.zero)
      .watch()
      .map(
        (all) => [
          for (final a in all)
            if (a.id == 'bancolombia')
              a.copyWith(
                status: ConnectionStatus.needsReconnect,
                lastSync: DateTime(2026, 10, 10, 9),
              )
            else
              a,
        ],
      ),
);

/// Movimientos, registrar, importar, reglas y resúmenes.
final List<AppScreen> transactionScreens = [
  const AppScreen('16-movimientos', Routes.transactions),
  AppScreen(
    '16b-movimientos-explicacion',
    Routes.transactions,
    overrides: [_transactionsAre(_toReview)],
    act: (t) => tapNamed(t, 'Cómo lo calculamos'),
  ),
  AppScreen(
    '16c-movimientos-mas',
    Routes.transactions,
    act: (t) => tapNamed(t, 'Más opciones'),
  ),
  AppScreen(
    '16d-movimientos-filtrados',
    Routes.transactions,
    act: (t) async {
      await tapOn(t, find.text('Filtros'));
      await tapOn(t, find.text('Todo el historial'));
      await tapOn(t, find.text('Davivienda, negocio'));
      await tapOn(t, find.text('Nequi'));
      await tapOn(t, find.text('Suscripciones'));
      await tapOn(t, find.text('Mercado'));
      await tapOn(t, find.textContaining(RegExp(r'^Ver \d')));
    },
  ),
  AppScreen(
    '16e-movimientos-por-revisar',
    Routes.transactions,
    overrides: [_transactionsAre(_toReview)],
  ),
  AppScreen(
    '16f-movimientos-otra-vista',
    Routes.transactions,
    scope: 'personal',
    act: (t) => _search(t, 'figma'),
  ),
  AppScreen(
    '16g-movimientos-sin-resultados',
    Routes.transactions,
    act: (t) => _search(t, 'zzz'),
  ),
  AppScreen(
    '16h-movimientos-buscar',
    Routes.transactions,
    act: (t) => _search(t, 'nequi'),
  ),
  AppScreen(
    '16i-movimientos-vacio',
    Routes.transactions,
    overrides: [_transactionsAre(const [])],
  ),
  AppScreen(
    '16j-movimientos-falla',
    Routes.transactions,
    overrides: [_transactionsFail],
  ),
  AppScreen(
    '16k-movimientos-carga',
    Routes.transactions,
    overrides: [_transactionsWait],
    settle: false,
    act: _appear,
  ),
  AppScreen(
    '16l-movimientos-viejos',
    Routes.transactions,
    overrides: [_transactionsStale],
  ),
  AppScreen(
    '16m-movimientos-sin-red',
    Routes.transactions,
    overrides: [offline],
  ),
  AppScreen(
    '16n-movimientos-banco-atrasado',
    Routes.transactions,
    overrides: [_bankBehind],
  ),
  const AppScreen('21-gasto', Routes.addExpense),
  AppScreen(
    '21b-gasto-cuenta',
    Routes.addExpense,
    act: (t) => _openField(t, 'Pagaste con'),
  ),
  AppScreen(
    '21c-gasto-comercio',
    Routes.addExpense,
    act: (t) => _openField(t, 'Comercio y nota'),
  ),
  AppScreen(
    '21d-gasto-categorias',
    Routes.addExpense,
    act: (t) => _openField(t, 'Más'),
  ),
  AppScreen(
    '21e-gasto-efectivo',
    Routes.addExpense,
    overrides: [
      accountsAre(() => Stream.value([_cash])),
    ],
  ),
  AppScreen(
    '21f-gasto-dolares',
    Routes.addExpense,
    overrides: [
      accountsAre(() => Stream.value([_dollars])),
    ],
    act: (t) => _type(t, ['2', '0', 'Coma', '5']),
  ),
  const AppScreen(
    '21g-gasto-factura',
    Routes.addExpense,
    extra: AddPrefill.receipt(
      amount: 85400,
      title: 'Éxito Calle 80',
      categoryId: 'mercado',
      nit: '890.900.608-9',
    ),
  ),
  const AppScreen('21h-gasto-sin-monto', Routes.addExpense, act: _save),
  AppScreen(
    '21i-gasto-sugerencia',
    Routes.addExpense,
    act: (t) async {
      await _type(t, ['9', '9', 'Tres ceros', 'Tres ceros']);
      await _openField(t, 'Comercio y nota');
      await writeIn(t, 'Comercio o persona', 'Netflix');
      await writeIn(t, 'Nota (si quieres)', 'La que compartimos con Laura');
      await tapOn(t, find.text('Usar estos datos'));
    },
  ),
  AppScreen(
    '21j-gasto-sin-cuentas',
    Routes.addExpense,
    overrides: [accountsAre(() => Stream.value(const []))],
  ),
  AppScreen(
    '21k-gasto-cuentas-fallan',
    Routes.addExpense,
    overrides: [accountsAre(() => Stream.error(Exception('sin red')))],
  ),
  AppScreen('21l-gasto-sin-red', Routes.addExpense, overrides: [offline]),
  AppScreen(
    '21m-gasto-falla',
    Routes.addExpense,
    overrides: [cannotAdd],
    act: _failToSave,
  ),
  AppScreen(
    '21n-gasto-falla-sin-red',
    Routes.addExpense,
    overrides: [cannotAdd, offline],
    act: _failToSave,
  ),
  AppScreen(
    '21o-gasto-cuenta-en-rojo',
    Routes.addExpense,
    overrides: [
      accountsAre(() => Stream.value([_overdrawn])),
    ],
  ),
  AppScreen(
    '21p-gasto-cuentas-tardan',
    Routes.addExpense,
    settle: false,
    overrides: [accountsAre(() => StreamController<List<Account>>().stream)],
    act: (t) async {
      await _appear(t);
      await t.pump(slowAfter);
    },
  ),
  const AppScreen('22-ingreso', Routes.addIncome),
  const AppScreen('24-escanear', Routes.scanReceipt),
  AppScreen(
    '24b-escanear-ilegible',
    Routes.scanReceipt,
    overrides: [_reads(ReceiptProblem.unreadable)],
    act: (t) => tapOn(t, find.text('Abrir la cámara')),
  ),
  AppScreen(
    '24c-escanear-sin-camara',
    Routes.scanReceipt,
    overrides: [_reads(ReceiptProblem.cameraDenied)],
    act: (t) => tapOn(t, find.text('Abrir la cámara')),
  ),
  const AppScreen('25-importar-extracto', Routes.importStatement),
  AppScreen(
    '25b-importar-clave',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('extracto_octubre.pdf', '%PDF-1.7 /Encrypt 3 0 R')],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await writeIn(t, 'Clave del PDF', '12');
      await tapOn(t, find.text('Abrir extracto'));
    },
  ),
  AppScreen(
    '25c-importar-revisar',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) => tapOn(t, find.text('Elegir archivo')),
  ),
  AppScreen(
    '25d-importar-lado',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _unsigned)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.text('Importar 2'));
    },
  ),
  AppScreen(
    '25e-importar-tarjeta',
    Routes.importStatementTo('visa'),
    overrides: [_picks('visa.csv', _card)],
    act: (t) => tapOn(t, find.text('Elegir archivo')),
  ),
  AppScreen(
    '25f-importar-columnas',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.text('Elegir columnas'));
    },
  ),
  AppScreen(
    '25g-importar-columna',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.text('Elegir columnas'));
      await tapOn(t, find.text('Valor'));
    },
  ),
  AppScreen(
    '25h-importar-listo',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.textContaining(RegExp(r'^Importar \d')));
    },
  ),
  AppScreen(
    '25i-importar-falla',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('foto.jpg', 'x')],
    act: (t) => tapOn(t, find.text('Elegir archivo')),
  ),
  AppScreen(
    '30b-cuenta-movimientos',
    Routes.accountTransactions('bancolombia'),
  ),
  AppScreen(
    '30b-cuenta-movimientos-historial',
    Routes.accountTransactions('visa'),
    act: (t) async {
      await _search(t, 'spotify');
      await _search(t, 'netflix');
      await tapOn(t, find.text('Ver todas las fechas'));
    },
  ),
  AppScreen('30b-cuenta-movimientos-vacia', Routes.accountTransactions('nu')),
  AppScreen(
    '30b-cuenta-movimientos-ya-no-esta',
    Routes.accountTransactions('otra'),
  ),
  AppScreen(
    '30b-cuenta-movimientos-efectivo',
    Routes.accountTransactions('efectivo'),
    overrides: [
      accountsAre(() => Stream.value([_cash, _overdrawn])),
      _transactionsAre(_withdrawn),
    ],
  ),
  AppScreen(
    '30b-cuenta-movimientos-efectivo-cuenta',
    Routes.accountTransactions('efectivo'),
    overrides: [
      accountsAre(() => Stream.value([_cash, _overdrawn])),
      _transactionsAre(_withdrawn),
    ],
    act: (t) => tapNamed(t, 'Cómo lo calculamos'),
  ),
  AppScreen(
    '30b-cuenta-movimientos-carga',
    Routes.accountTransactions('nequi'),
    overrides: [_transactionsWait],
    settle: false,
    act: _appear,
  ),
  AppScreen('35-movimiento', Routes.transaction('t1')),
  AppScreen(
    '35b-movimiento-categoria',
    Routes.transaction('t1'),
    act: (t) => tapOn(t, find.text('Categoría')),
  ),
  AppScreen(
    '35c-movimiento-propio',
    Routes.transaction('a'),
    overrides: [_transactionsAre(_toReview)],
  ),
  AppScreen('35d-movimiento-ingreso', Routes.transaction('t9')),
  AppScreen('35e-movimiento-ya-no-esta', Routes.transaction('no')),
  AppScreen(
    '35i-movimiento-pago-de-factura',
    Routes.transaction('pago'),
    overrides: [_transactionsAre(_invoicePaid)],
  ),
  AppScreen(
    '35j-movimiento-de-un-aviso',
    Routes.transaction('aviso'),
    overrides: [_transactionsAre(_noticed)],
  ),
  AppScreen(
    '35f-movimiento-carga',
    Routes.transaction('t1'),
    overrides: [_transactionsWait],
    settle: false,
    act: _appear,
  ),
  AppScreen(
    '35g-movimiento-falla',
    Routes.transaction('t1'),
    overrides: [_transactionsFail],
  ),
  AppScreen(
    '35h-movimiento-viejo',
    Routes.transaction('t4'),
    overrides: [_transactionsStale],
  ),
  AppScreen('36-movimiento-traslado', Routes.transaction('t7')),
  AppScreen(
    '36b-movimiento-traslado-cuenta',
    Routes.transaction('t4'),
    act: (t) => tapOn(t, find.text('Fue un traslado entre tus cuentas')),
  ),
  const AppScreen('37-traslados', Routes.reviewTransfers),
  AppScreen(
    '37b-traslados-listo',
    Routes.reviewTransfers,
    act: (t) async {
      await tapOn(t, find.text('Sí, es un traslado'));
      await tapOn(t, find.text('Sí, es un traslado'));
    },
  ),
  AppScreen(
    '37c-traslados-ninguno',
    Routes.reviewTransfers,
    overrides: [_transactionsAre(const [])],
  ),
  AppScreen(
    '37d-traslados-carga',
    Routes.reviewTransfers,
    overrides: [_transactionsWait],
    settle: false,
    act: _appear,
  ),
  AppScreen(
    '37e-traslados-desconocido',
    Routes.reviewTransfers,
    overrides: [_transactionsAre(_toReview)],
  ),
  AppScreen(
    '38-filtros',
    Routes.transactions,
    act: (t) => tapOn(t, find.text('Filtros')),
  ),
  const AppScreen('46-reglas', Routes.rules),
  AppScreen('46b-reglas-con-reglas', Routes.rules, overrides: [_rules]),
  AppScreen(
    '46c-reglas-sin-contar',
    Routes.rules,
    overrides: [_rules, _transactionsFail],
  ),
  const AppScreen('47-regla-nueva', Routes.newRule),
  AppScreen(
    '47b-regla-sin-datos',
    Routes.newRule,
    act: (t) => tapOn(t, find.text('Crear regla')),
  ),
  AppScreen(
    '47c-regla-cambiar',
    Routes.newRuleFor(keyword: 'Rappi', categoryId: 'mercado'),
    overrides: [_rules],
  ),
  const AppScreen('48-resumenes', Routes.summaries),
  const AppScreen('48c-resumen-en-rojo', Routes.summaries, scope: 'personal'),
  AppScreen(
    '48d-resumen-mes-cerrado',
    Routes.summaries,
    act: (t) => tapOn(t, find.text('Septiembre')),
  ),
  AppScreen(
    '48e-resumen-mes-vacio',
    Routes.summaries,
    scope: 'business',
    act: (t) => tapOn(t, find.text('Agosto', skipOffstage: false)),
  ),
  AppScreen(
    '48f-resumen-por-revisar',
    Routes.summaries,
    overrides: [_transactionsAre(_toReview)],
  ),
  AppScreen(
    '48g-resumen-vacio',
    Routes.summaries,
    overrides: [_transactionsAre(const [])],
  ),
  AppScreen(
    '48h-resumen-carga',
    Routes.summaries,
    overrides: [_transactionsWait],
    settle: false,
    act: _appear,
  ),
  AppScreen(
    '48i-resumen-falla',
    Routes.summaries,
    overrides: [_transactionsFail],
  ),
  AppScreen(
    '48j-resumen-viejo',
    Routes.summaries,
    overrides: [_transactionsStale],
  ),
  AppScreen(
    '48k-resumen-categoria-vacia',
    Routes.categoryExpenses(
      'hogar',
      DateTime(2026, 10),
      DateTime(2026, 10, 24),
    ),
  ),
  AppScreen(
    '48l-resumen-categoria-carga',
    Routes.categoryExpenses(
      'hogar',
      DateTime(2026, 10),
      DateTime(2026, 10, 24),
    ),
    overrides: [_transactionsWait],
    settle: false,
    act: _appear,
  ),
  AppScreen(
    '48m-resumen-categoria-negocio',
    Routes.categoryExpenses(
      'software',
      DateTime(2026, 10),
      DateTime(2026, 10, 24),
    ),
    scope: 'business',
  ),
  AppScreen(
    '48b-resumen-categoria',
    Routes.categoryExpenses(
      'otros',
      DateTime(2026, 10),
      DateTime(2026, 10, 24),
    ),
  ),
];

/// Una pantalla que carga no se queda quieta: hay que darle tiempo de llegar.
Future<void> _appear(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

/// Lo que trajo un extracto: dos que parecen traslados y no cuentan, y un gasto
/// anotado a mano con su nota.
final List<Transaction> _toReview = [
  Transaction(
    id: 'a',
    title: 'Restaurante Andrés',
    amount: 80000,
    kind: TransactionKind.expense,
    accountId: 'nequi',
    categoryId: 'salidas',
    ownership: Ownership.personal,
    date: DateTime(2026, 10, 21, 20, 5),
    note: 'Cumpleaños de Laura',
    source: TransactionSource.manual,
  ),
  for (final (id, title, amount) in [
    ('b', 'Pago tarjeta de crédito Fundación Alameda', 900000),
    ('c', 'Traslado a Nequi', 250000),
  ])
    Transaction(
      id: id,
      title: title,
      amount: amount,
      kind: TransactionKind.expense,
      accountId: 'bancolombia',
      categoryId: 'otros',
      ownership: Ownership.personal,
      date: DateTime(2026, 10, 20),
      needsReview: true,
      source: TransactionSource.imported,
    ),
];

/// Una regla que cubre, una que se creó sin cambiar lo que ya había y una que
/// aún no nombra a nadie.
final Override _rules = categoryRulesProvider.overrideWith(_SomeRules.new);

class _SomeRules extends CategoryRulesNotifier {
  @override
  List<CategoryRule> build() => const [
    CategoryRule(keyword: 'Éxito', categoryId: 'mercado'),
    CategoryRule(keyword: 'Rappi pedido', categoryId: 'salidas'),
    CategoryRule(keyword: 'Rappi', categoryId: 'mercado'),
    CategoryRule(
      keyword: 'Administración Conjunto Residencial Alameda',
      categoryId: 'hogar',
    ),
  ];
}

/// Toca teclas del teclado de montos, por su nombre. En una pantalla muy baja
/// el teclado también se desliza.
Future<void> _type(WidgetTester tester, List<String> keys) async {
  for (final k in keys) {
    final key = find.bySemanticsLabel(k).last;
    await tester.ensureVisible(key);
    await tester.pumpAndSettle();
    await tester.tap(key);
    await tester.pumpAndSettle();
  }
}

/// Toca un dato del formulario, aunque haya que deslizar para verlo.
Future<void> _openField(WidgetTester tester, String label) =>
    tapOn(tester, find.text(label, skipOffstage: false));

/// El botón, que con letra grande dice lo mismo que la barra de arriba.
Future<void> _save(WidgetTester tester) =>
    tapOn(tester, find.widgetWithText(AppButton, 'Registrar gasto'));

/// Registra un gasto que no se puede guardar (ver [cannotAdd]).
Future<void> _failToSave(WidgetTester tester) async {
  await _type(tester, ['8', '5', '4', '0', '0']);
  await _save(tester);
  expect(find.textContaining('No pudimos guardar el gasto'), findsOneWidget);
}

/// El servidor no recibe movimientos nuevos.
final Override cannotAdd = transactionsRepositoryProvider.overrideWith(
  (_) => _FullLedger(),
);

class _FullLedger extends MockTransactionsRepository {
  _FullLedger() : super(now: () => testNow, latency: Duration.zero);

  @override
  Future<void> add(Transaction transaction) async =>
      throw Exception('sin respuesta');
}

/// El teléfono se quedó sin internet.
final Override offline = connectionMonitorProvider.overrideWithValue(
  const _NoNetwork(),
);

class _NoNetwork implements ConnectionMonitor {
  const _NoNetwork();

  @override
  Stream<bool> watch() => Stream.value(false);
}

final Account _cash = Account(
  id: 'efectivo',
  institution: 'Efectivo',
  kind: AccountKind.cash,
  last4: '',
  ownership: Ownership.personal,
  balance: 200000,
  status: ConnectionStatus.manual,
  lastSync: DateTime(2026, 10, 24),
);

/// Una cuenta sobregirada.
final Account _overdrawn = Account(
  id: 'nequi',
  institution: 'Nequi',
  kind: AccountKind.wallet,
  last4: '8901',
  ownership: Ownership.personal,
  balance: -350000,
  status: ConnectionStatus.connected,
  lastSync: DateTime(2026, 10, 24),
);

/// Un gasto anotado a mano que resultó ser plata sacada de Nequi, y lo que se
/// pagó con ella.
final List<Transaction> _withdrawn = [
  Transaction(
    id: 'a',
    title: 'Gasto',
    amount: 60000,
    kind: TransactionKind.transfer,
    accountId: 'nequi',
    categoryId: Categories.internal.id,
    ownership: Ownership.personal,
    date: DateTime(2026, 10, 23, 10, 20),
    source: TransactionSource.manual,
    counterpartId: 'efectivo',
  ),
  Transaction(
    id: 'b',
    title: 'Panadería La Espiga',
    amount: 8000,
    kind: TransactionKind.expense,
    accountId: 'efectivo',
    categoryId: 'mercado',
    ownership: Ownership.personal,
    date: DateTime(2026, 10, 23, 11, 5),
    source: TransactionSource.manual,
  ),
];

/// El depósito con el que pagaron una factura, con lo que anotó la persona.
final List<Transaction> _invoicePaid = [
  Transaction(
    id: 'pago',
    title: 'Transferencia Studio Norte',
    amount: 2380000,
    kind: TransactionKind.income,
    accountId: 'davivienda',
    categoryId: 'honorarios',
    ownership: Ownership.business,
    date: DateTime(2026, 10, 4, 9, 40),
    note: 'Llegó un día tarde. Factura F-0040',
  ),
];

/// Una compra en dólares que trajo un aviso del banco.
final List<Transaction> _noticed = [
  Transaction(
    id: 'aviso',
    title: 'Amazon Web Services',
    amount: 1249338,
    kind: TransactionKind.expense,
    accountId: 'visa',
    categoryId: 'software',
    ownership: Ownership.business,
    date: DateTime(2026, 10, 22, 6, 12),
    source: TransactionSource.notice,
    original: (currency: Currency.usd, amount: 304.72),
  ),
];

final Account _dollars = Account(
  id: 'wise',
  institution: 'Wise',
  kind: AccountKind.savings,
  last4: '',
  ownership: Ownership.personal,
  balance: 1230000,
  status: ConnectionStatus.manual,
  lastSync: DateTime(2026, 10, 24),
  currency: Currency.usd,
  rate: 4100,
);

/// La cámara falla siempre por [problem].
Override _reads(ReceiptProblem problem) =>
    receiptReaderProvider.overrideWithValue(_FailingReader(problem));

class _FailingReader implements ReceiptReader {
  const _FailingReader(this.problem);

  final ReceiptProblem problem;

  @override
  Future<AddPrefill?> read() async => throw ReceiptException(problem);
}

Override _transactionsAre(List<Transaction> list) =>
    transactionsProvider.overrideWith((ref) => Stream.value(list));

final Override _transactionsFail = transactionsProvider.overrideWith(
  (ref) => Stream.error(Exception('sin red')),
);

final Override _transactionsWait = transactionsProvider.overrideWith(
  (ref) => Stream.fromFuture(Completer<List<Transaction>>().future),
);

/// Ya habían cargado y la siguiente actualización falló.
final Override _transactionsStale = transactionsProvider.overrideWith((
  ref,
) async* {
  yield await currentOf(ref.watch(transactionsRepositoryProvider).watch());
  throw Exception('sin red');
});

/// Un extracto con un repetido, un traslado y un renglón ilegible.
const String _statement = '''
Fecha;Descripción;Valor
24/10/2026;COMPRA EN EXITO CHAPINERO;-85.400
23/10/2026;PAGO TARJETA VISA;-200.000
22/10/2026;UBER   TRIP;-18.900,00
21/10/2026;COMPRA ILEGIBLE;??
20/10/2026;ABONO NOMINA FUNDACION PARA EL DESARROLLO;3.200.000
''';

/// Sin signos: no se sabe si son gastos.
const String _unsigned = '''
Fecha;Descripción;Valor
24/10/2025;PANADERIA LA ESPIGA;8.000
23/10/2025;TOSTAO CALLE 72;7.500
''';

/// Una tarjeta: las compras vienen en positivo.
const String _card = '''
Fecha;Descripción;Valor original;Cuotas
24/10/2026;PANADERIA LA ESPIGA;8.000;1
23/10/2026;ELECTRODOMESTICOS DEL NORTE;1.249.900;12
12/10/2026;ABONO SUCURSAL VIRTUAL;-1.320.000;0
''';

Override _picks(String name, String text) =>
    statementPickerProvider.overrideWithValue(
      _FixedPicker(
        StatementFile(name: name, bytes: Uint8List.fromList(utf8.encode(text))),
      ),
    );

/// El selector del teléfono, con el archivo ya elegido.
class _FixedPicker implements StatementPicker {
  const _FixedPicker(this.file);

  final StatementFile file;

  @override
  Future<StatementFile?> pick() async => file;
}
