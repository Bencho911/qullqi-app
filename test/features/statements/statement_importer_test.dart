import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

DateTime _now() => testNow;

StatementLine _line(int day, String description, int amount) => StatementLine(
  date: DateTime(2026, 10, day),
  description: description,
  amount: amount,
);

class _World {
  final accounts = MockAccountsRepository(now: _now, latency: Duration.zero);
  final transactions = MockTransactionsRepository(
    now: _now,
    latency: Duration.zero,
  );
  late final ledger = LocalLedger(
    transactions: transactions,
    accounts: accounts,
    now: _now,
    seen: () => shown,
  );

  /// Lo que la app tiene a la vista, si la prueba lo dice.
  List<Transaction>? shown;
  List<CategoryRule> rules = const [];
  late final importer = LocalStatementImporter(
    ledger: ledger,
    business: LocalBusinessLedger(
      invoices: MockInvoicesRepository(now: _now, latency: Duration.zero),
      bills: MockBillsRepository(now: _now, latency: Duration.zero),
      ledger: ledger,
      now: _now,
    ),
    rules: () => rules,
  );

  Future<Account> account(String id) async =>
      (await currentOf(accounts.watch())).firstWhere((a) => a.id == id);

  Future<List<Transaction>> all() => currentOf(transactions.watch());
}

/// Un extracto de Nequi de octubre, con el [text] de sus renglones.
Override _picks(String text) => statementPickerProvider.overrideWithValue(
  _Picker(
    StatementFile(
      name: 'nequi.csv',
      bytes: Uint8List.fromList(utf8.encode('Fecha;Descripción;Valor\n$text')),
    ),
  ),
);

class _Picker implements StatementPicker {
  const _Picker(this.file);

  final StatementFile file;

  @override
  Future<StatementFile?> pick() async => file;
}

/// Un servidor que compara cuando la prueba lo dice, o que no puede.
class _Remote implements StatementImporter {
  _Remote(this.local);

  final StatementImporter local;

  /// Mientras no se complete, comparar espera.
  static Completer<void>? gate;
  static bool fails = false;

  @override
  Future<List<ImportCandidate>> compare(
    Account account,
    List<StatementLine> lines,
  ) async {
    await gate?.future;
    if (fails) throw Exception('sin red');
    return await local.compare(account, lines);
  }

  @override
  Future<List<Transaction>> import(
    Account account,
    List<StatementLine> lines, {
    String? requestId,
    void Function(int done)? onProgress,
  }) => local.import(
    account,
    lines,
    requestId: requestId,
    onProgress: onProgress,
  );

  @override
  Future<List<Invoice>> undo(List<Transaction> added) => local.undo(added);
}

final Override _remote = statementImporterProvider.overrideWith(
  (ref) => _Remote(
    LocalStatementImporter(
      ledger: ref.watch(localLedgerProvider),
      business: ref.watch(businessLedgerProvider),
      rules: () => const [],
    ),
  ),
);

List<Transaction> _imported(ProviderContainer c) => [
  for (final t in c.read(transactionsProvider).requireValue)
    if (t.source == TransactionSource.imported) t,
];

void main() {
  group('Comparar, traer y deshacer', () {
    test('comparar dice cuál ya está, y no cambia nada', () async {
      final w = _World();
      final before = await w.all();
      final found = await w.importer.compare(await w.account('nequi'), [
        _line(20, 'Panadería', -8000),
        _line(24, 'Compra en Éxito', -85400),
      ]);
      expect(
        [for (final c in found) (c.index, c.match?.title)],
        [(1, 'Éxito Chapinero'), (0, null)],
      );
      expect(await w.all(), before);
    });

    test('ve también lo que se estaba guardando', () async {
      final w = _World();
      final nequi = await w.account('nequi');
      final (_, found) = await (
        w.ledger.record(
          kind: TransactionKind.expense,
          amount: 8000,
          accountId: 'nequi',
          categoryId: 'otros',
          ownership: Ownership.personal,
          title: 'Pan',
          date: DateTime(2026, 10, 20, 9),
        ),
        w.importer.compare(nequi, [_line(20, 'Panadería', -8000)]),
      ).wait;
      expect(found.single.match?.title, 'Pan');
    });

    test('lo que trae lleva su número y la categoría de las reglas de hoy, y '
        'no mueve el saldo', () async {
      final w = _World();
      final nequi = await w.account('nequi');
      w.rules = const [CategoryRule(keyword: 'panaderia', categoryId: 'hogar')];
      final added = await w.importer.import(nequi, [
        _line(20, 'Panadería', -8000),
        _line(21, 'Traslado a Bancolombia', -50000),
      ], requestId: '77-0');
      expect(
        [for (final t in added) (t.id, t.categoryId, t.needsReview)],
        [('x-77-0-0', 'hogar', false), ('x-77-0-1', 'otros', true)],
      );
      expect((await w.account('nequi')).balance, nequi.balance);
      // Repetir el envío no los repite.
      await w.importer.import(nequi, [
        _line(20, 'Panadería', -8000),
        _line(21, 'Traslado a Bancolombia', -50000),
      ], requestId: '77-0');
      expect(
        (await w.all()).where((t) => t.id.startsWith('x-77-0')),
        hasLength(2),
      );
    });

    test('lo que se acaba de deshacer no figura como repetido', () async {
      final w = _World();
      final nequi = await w.account('nequi');
      final lines = [_line(20, 'Panadería', -8000)];
      final added = await w.importer.import(nequi, lines, requestId: '1');
      expect((await w.importer.compare(nequi, lines)).single.duplicate, isTrue);
      // La lista a la vista todavía no se entera.
      w.shown = await w.all();
      expect(await w.importer.undo(added), isEmpty);
      expect(
        (await w.importer.compare(nequi, lines)).single.duplicate,
        isFalse,
      );
    });
  });

  group('Lo que no llega a un peso', () {
    test('se salta en pesos, y no en otra moneda', () {
      final lines = [
        for (final exact in [0.35, -0.49, 0.5, -20.5])
          StatementLine(
            date: DateTime(2026, 10, 20),
            description: 'Abono intereses',
            amount: exact.round(),
            exact: exact,
          ),
      ];
      expect([for (final l in inPesos(lines, rate: 1)) l.amount], [1, -21]);
      // Treinta y cinco centavos de dólar son más de mil pesos.
      expect(
        [for (final l in inPesos(lines, rate: 4100)) l.amount],
        [1435, -2009, 2050, -84050],
      );
    });

    testWidgets('no entra como un movimiento de cero, y se dice', (
      tester,
    ) async {
      final container = await openAt(
        tester,
        Routes.importStatementTo('nequi'),
        overrides: [
          _picks(
            '19/10/2026;ABONO INTERESES AHORROS;0,35\n'
            '20/10/2026;PANADERIA;-8.000\n'
            '21/10/2026;ABONO INTERESES AHORROS;0,41\n'
            '22/10/2026;NOMINA;90.000',
          ),
        ],
      );
      await tapText(tester, 'Elegir archivo');
      expect(find.text('Encontramos 2 movimientos'), findsWidgets);
      expect(
        find.textContaining('Dejamos por fuera 2 que no llegan a un peso.'),
        findsOneWidget,
      );
      // Al voltear los signos, lo que se quitó sigue siendo lo mismo.
      await tapText(tester, 'Nomina');
      await tapText(tester, 'Cambiar signos');
      expect(find.text(r'Entraron $8.000.'), findsOneWidget);
      await tapText(tester, 'Importar 1');
      expect(_imported(container).single.title, 'Panaderia');
    });

    testWidgets('si no trae nada más, no hay qué importar', (tester) async {
      await openAt(
        tester,
        Routes.importStatementTo('nequi'),
        overrides: [_picks('19/10/2026;ABONO INTERESES AHORROS;0,35')],
      );
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text('No encontramos movimientos en el archivo'),
        findsOneWidget,
      );
    });
  });

  group('Mientras se compara', () {
    setUp(() {
      _Remote.gate = null;
      _Remote.fails = false;
    });

    Future<ProviderContainer> open(WidgetTester tester) => openAt(
      tester,
      Routes.importStatementTo('nequi'),
      overrides: [
        _remote,
        _picks(
          '24/10/2026;COMPRA EN EXITO CHAPINERO;-85.400\n'
          '22/10/2026;NOMINA;90.000',
        ),
      ],
    );

    testWidgets('cambiar los signos espera la respuesta para importar', (
      tester,
    ) async {
      final container = await open(tester);
      await tapText(tester, 'Elegir archivo');
      expect(find.text('Importar 1'), findsOneWidget);

      _Remote.gate = Completer<void>();
      await tester.tap(find.text('Cambiar signos'));
      await tester.pump();
      expect(find.text('Comparando…'), findsOneWidget);
      // Todavía no se sabe qué está repetido: importar no hace nada.
      await tester.tap(find.byType(AppButton).first, warnIfMissed: false);
      await tester.pump();
      expect(_imported(container), isEmpty);

      _Remote.gate!.complete();
      await tester.pumpAndSettle();
      // Al revés, la compra del Éxito ya no es la que estaba.
      await tapText(tester, 'Importar 2');
      expect(
        {for (final t in _imported(container)) t.signedAmount},
        {85400, -90000},
      );
    });

    testWidgets('si no se puede, no deja importar y se reintenta', (
      tester,
    ) async {
      final container = await open(tester);
      await tapText(tester, 'Elegir archivo');
      _Remote.fails = true;
      await tapText(tester, 'Cambiar signos');
      expect(
        find.text('No pudimos ver qué movimientos ya tienes'),
        findsOneWidget,
      );
      expect(find.textContaining('Importar 2'), findsNothing);
      _Remote.fails = false;
      await tapText(tester, 'Reintentar');
      expect(find.text('Importar 1'), findsOneWidget);
      expect(_imported(container), isEmpty);
    });

    testWidgets('si no contesta, no se queda esperando para siempre', (
      tester,
    ) async {
      await open(tester);
      _Remote.gate = Completer<void>();
      await tester.tap(find.text('Elegir archivo'));
      await tester.pump();
      await tester.pump(busyLimit);
      await tester.pumpAndSettle();
      expect(
        find.text('No pudimos ver qué movimientos ya tienes'),
        findsOneWidget,
      );
      _Remote.gate = null;
      await tapText(tester, 'Reintentar');
      expect(find.text('Importar 1'), findsOneWidget);
    });

    testWidgets('dejar de esperar no abre la revisión después', (tester) async {
      await open(tester);
      _Remote.gate = Completer<void>();
      await tester.tap(find.text('Elegir archivo'));
      await tester.pump();
      expect(find.text('Leyendo tu extracto'), findsOneWidget);
      await tester.pump(slowAfter);
      await tester.tap(find.text('Dejar de esperar'));
      await tester.pumpAndSettle();
      expect(find.text('Elegir archivo'), findsOneWidget);
      _Remote.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Elegir archivo'), findsOneWidget);
      expect(find.textContaining('Encontramos'), findsNothing);
    });

    testWidgets('si deshacer salió y comparar no, se dice lo que pasó', (
      tester,
    ) async {
      final container = await open(tester);
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 1');
      expect(_imported(container), hasLength(1));
      _Remote.fails = true;
      await tapText(tester, 'Deshacer la importación');
      expect(_imported(container), isEmpty);
      expect(
        find.text('Quitamos el movimiento que habías traído'),
        findsOneWidget,
      );
      expect(
        find.text('No pudimos ver qué movimientos ya tienes'),
        findsOneWidget,
      );
    });
  });
}
