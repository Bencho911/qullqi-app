import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/account_owner.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/rules/data/rule_keeper.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/sales/data/billing.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../helpers/actions.dart';
import '../helpers/money_flows.dart';
import '../helpers/pump.dart';

/// Los datos de la demostración, dados como los da un servidor: se leen y ya.
/// Si una pantalla o una operación necesitara un paso suelto (marcar, reabrir,
/// mover un saldo), aquí no lo encontraría.
mixin _OnlyReads {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts with _OnlyReads implements AccountsRepository {
  final _demo = MockAccountsRepository(now: _now, latency: Duration.zero);

  @override
  Stream<List<Account>> watch() => _demo.watch();
}

class _Transactions with _OnlyReads implements TransactionsRepository {
  final _demo = MockTransactionsRepository(now: _now, latency: Duration.zero);

  /// Uno que se puede eliminar, con los de siempre.
  static final byHand = Transaction(
    id: 'm-1',
    title: 'Tienda de la esquina',
    amount: 20000,
    kind: TransactionKind.expense,
    accountId: 'nequi',
    categoryId: 'mercado',
    ownership: Ownership.personal,
    date: testNow,
    source: TransactionSource.manual,
  );

  @override
  Stream<List<Transaction>> watch() =>
      _demo.watch().map((all) => [byHand, ...all]);
}

class _Invoices with _OnlyReads implements InvoicesRepository {
  final _demo = MockInvoicesRepository(now: _now, latency: Duration.zero);

  @override
  Stream<List<Invoice>> watch() => _demo.watch();
}

class _Bills with _OnlyReads implements BillsRepository {
  final _demo = MockBillsRepository(now: _now, latency: Duration.zero);

  @override
  Stream<List<Bill>> watch() => _demo.watch();
}

class _Quotes with _OnlyReads implements QuotesRepository {
  final _demo = MockQuotesRepository(now: _now, latency: Duration.zero);

  @override
  Stream<List<Quote>> watch() => _demo.watch();
}

class _Templates with _OnlyReads implements InvoiceTemplatesRepository {
  /// Con la de octubre sin registrar.
  @override
  Stream<List<InvoiceTemplate>> watch() => Stream.value([
    InvoiceTemplate(
      id: 'tpl',
      client: 'Cliente Mensual',
      concept: 'Hosting',
      base: 500000,
      chargesIva: false,
      dayOfMonth: 10,
      termDays: 30,
      activeSince: DateTime(2026, 10),
    ),
  ]);
}

DateTime _now() => testNow;

/// Lo que se le pidió al servidor, en orden. No cambia nada: aquí importa qué
/// se pide, y cuántas veces.
class _Server {
  final asked = <String>[];

  Future<void> ask(String what) async => asked.add(what);

  Reopened reopened(String what) =>
      (invoices: const [], bill: null, undo: () => ask('deshacer: $what'));

  late final List<Override> overrides = [
    accountsRepositoryProvider.overrideWithValue(_Accounts()),
    transactionsRepositoryProvider.overrideWithValue(_Transactions()),
    invoicesRepositoryProvider.overrideWithValue(_Invoices()),
    billsRepositoryProvider.overrideWithValue(_Bills()),
    quotesRepositoryProvider.overrideWithValue(_Quotes()),
    invoiceTemplatesRepositoryProvider.overrideWithValue(_Templates()),
    ledgerProvider.overrideWithValue(_Ledger(this)),
    businessLedgerProvider.overrideWithValue(_Business(this)),
    billingProvider.overrideWithValue(_Billing(this)),
    commitmentPaymentsProvider.overrideWithValue(_Payments(this)),
    accountOwnerProvider.overrideWithValue(_Owner(this)),
    ruleKeeperProvider.overrideWithValue(_Rules(this)),
    statementImporterProvider.overrideWithValue(_Importer(this)),
  ];
}

class _Ledger implements Ledger {
  _Ledger(this.server);
  final _Server server;

  @override
  Future<Transaction> record({
    required TransactionKind kind,
    required int amount,
    required String accountId,
    required String categoryId,
    required Ownership ownership,
    String? title,
    String? note,
    DateTime? date,
    String? requestId,
  }) async {
    await server.ask('anotar $amount en $accountId');
    return Transaction(
      id: 'm-$requestId',
      title: title ?? '',
      amount: amount,
      kind: kind,
      accountId: accountId,
      categoryId: categoryId,
      ownership: ownership,
      date: date ?? testNow,
      source: TransactionSource.manual,
    );
  }

  @override
  Future<void> change(Transaction before, Transaction after) => server.ask(
    'cambiar ${before.id}: ${before.categoryId} a ${after.categoryId}',
  );

  @override
  Future<void> editAll(
    Iterable<String> ids,
    Transaction Function(Transaction t) change,
  ) => server.ask('cambiar ${ids.length}');

  @override
  Future<void> remove(Transaction tx) => server.ask('borrar ${tx.title}');

  @override
  Future<void> removeAll(Iterable<String> ids) =>
      server.ask('borrar ${ids.length}');

  @override
  Future<void> restore(Transaction tx) => server.ask('devolver ${tx.id}');
}

class _Business implements BusinessLedger {
  _Business(this.server);
  final _Server server;

  @override
  Future<void> collect(String invoiceId, {required String accountId}) =>
      server.ask('cobrar $invoiceId en $accountId');

  @override
  Future<void> undoCollect(String invoiceId) =>
      server.ask('deshacer cobro de $invoiceId');

  @override
  Future<void> confirm(ReconcileSuggestion s) =>
      server.ask('confirmar ${s.id}');

  @override
  Future<void> undoConfirm(ReconcileSuggestion s) =>
      server.ask('deshacer confirmación ${s.id}');

  @override
  Future<void> pay(String billId, {required String accountId}) =>
      server.ask('pagar $billId desde $accountId');

  @override
  Future<void> undoPay(String billId) => server.ask('deshacer pago de $billId');

  @override
  Future<Bill> removeBill(Bill b) async {
    await server.ask('eliminar ${b.id}');
    return b;
  }

  @override
  Future<void> restoreBill(Bill b) => server.ask('devolver ${b.id}');

  @override
  Future<Reopened> removeMovement(Transaction tx) async {
    await server.ask('borrar ${tx.id}');
    return server.reopened('borrar ${tx.id}');
  }

  @override
  Future<List<Invoice>> removeMovements(Iterable<String> ids) async {
    await server.ask('borrar ${ids.length}');
    return const [];
  }

  @override
  Future<void> writeNote(Transaction tx, String written) =>
      server.ask('nota de ${tx.id}: $written');

  @override
  Future<Reopened> becameTransfer(Transaction before, Transaction after) async {
    final what = '${before.id} a ${after.counterpartId}';
    await server.ask('traslado de $what');
    return server.reopened('traslado de $what');
  }

  @override
  Future<Reopened> stillOwed(Invoice shown) async {
    await server.ask('sin pagar ${shown.id}');
    return server.reopened('sin pagar ${shown.id}');
  }

  @override
  Future<Reopened> stillOwedTo(Bill shown) async {
    await server.ask('sin pagar ${shown.id}');
    return server.reopened('sin pagar ${shown.id}');
  }
}

class _Billing implements Billing {
  _Billing(this.server);
  final _Server server;

  @override
  Future<String> accept(String quoteId) async {
    await server.ask('aceptar $quoteId');
    return 'f-42';
  }

  @override
  Future<void> undoAccept(String quoteId) =>
      server.ask('deshacer aceptar $quoteId');

  @override
  Future<QuoteStatus> setStatus(Quote quote, QuoteStatus status) async {
    await server.ask('${quote.id} queda ${status.name}');
    return status;
  }

  @override
  Future<Quote> removeQuote(Quote quote) async {
    await server.ask('eliminar ${quote.id}');
    return quote;
  }

  @override
  Future<void> restoreQuote(Quote quote) => server.ask('devolver ${quote.id}');

  @override
  Future<String?> registerMonth(String templateId, {DateTime? month}) async {
    await server.ask('registrar ${month!.year}-${month.month} de $templateId');
    return 'f-42';
  }

  @override
  Future<void> setMonthlyActive(
    InvoiceTemplate monthly, {
    required bool active,
  }) => server.ask('${monthly.id} ${active ? 'activa' : 'en pausa'}');

  @override
  Future<InvoiceTemplate> removeMonthly(InvoiceTemplate monthly) async {
    await server.ask('eliminar ${monthly.id}');
    return monthly;
  }

  @override
  Future<void> restoreMonthly(InvoiceTemplate monthly) =>
      server.ask('devolver ${monthly.id}');

  @override
  Future<RemovedInvoice> remove(Invoice shown) async {
    await server.ask('eliminar ${shown.id}');
    return RemovedInvoice(shown);
  }

  @override
  Future<void> restore(RemovedInvoice removed) =>
      server.ask('devolver ${removed.invoice.id}');
}

class _Payments implements CommitmentPayments {
  _Payments(this.server);
  final _Server server;

  @override
  Future<void> pay(Commitment c, {Account? from}) =>
      server.ask('pagar ${c.id} desde ${from?.id}');

  @override
  Future<void> close(List<Commitment> cycles) =>
      server.ask('cerrar ${cycles.length} de ${cycles.first.id}');

  @override
  Future<void> reopen(List<Commitment> cycles) =>
      server.ask('reabrir ${cycles.length} de ${cycles.first.id}');
}

class _Owner implements AccountOwner {
  _Owner(this.server);
  final _Server server;

  @override
  Future<void> change(
    String id, {
    required Ownership from,
    required Ownership to,
    Set<String> movements = const {},
  }) => server.ask('$id de ${from.name} a ${to.name}, con ${movements.length}');
}

class _Rules implements RuleKeeper {
  _Rules(this.server);
  final _Server server;

  @override
  Future<Undo> save(
    CategoryRule rule, {
    CategoryRule? instead,
    Set<String> apply = const {},
  }) async {
    final ids = [...apply]..sort();
    final what =
        '${rule.keyword} a ${rule.categoryId}'
        '${instead == null ? '' : ' en vez de ${instead.keyword}'}, '
        'con ${ids.join(' y ')}';
    await server.ask('regla $what');
    return () => server.ask('deshacer: regla $what');
  }

  @override
  Future<Undo> remove(CategoryRule rule) async {
    await server.ask('eliminar regla ${rule.keyword}');
    return () => server.ask('deshacer: eliminar regla ${rule.keyword}');
  }
}

class _Importer implements StatementImporter {
  _Importer(this.server);
  final _Server server;

  @override
  Future<List<ImportCandidate>> compare(
    Account account,
    List<StatementLine> lines,
  ) async {
    await server.ask('comparar ${lines.length} en ${account.id}');
    return [
      for (final (i, l) in lines.indexed) ImportCandidate(line: l, index: i),
    ];
  }

  @override
  Future<List<Transaction>> import(
    Account account,
    List<StatementLine> lines, {
    String? requestId,
    void Function(int done)? onProgress,
  }) async {
    await server.ask('importar ${lines.length} en ${account.id}');
    return importedFrom(
      lines,
      account: account,
      batch: requestId!,
      rules: const [],
    );
  }

  @override
  Future<List<Invoice>> undo(List<Transaction> added) async {
    await server.ask('quitar ${added.length}');
    return const [];
  }
}

class _Picker implements StatementPicker {
  @override
  Future<StatementFile?> pick() async => StatementFile(
    name: 'nequi.csv',
    bytes: Uint8List.fromList(
      utf8.encode(
        'Fecha;Descripción;Valor\n'
        '20/10/2026;PANADERIA;-8.000\n21/10/2026;NOMINA;90.000',
      ),
    ),
  );
}

/// Cada cosa que decide la persona es un solo pedido, y deshacerla, otro. Con
/// mala señal no puede quedar la mitad.
void main() {
  late _Server server;
  setUp(() => server = _Server());

  const tall = Size(390, 2400);

  Future<ProviderContainer> open(
    WidgetTester tester,
    String route, {
    Map<String, Object> prefs = const {},
  }) async {
    final container = await openAt(
      tester,
      route,
      size: tall,
      prefs: prefs,
      overrides: [
        ...server.overrides,
        statementPickerProvider.overrideWithValue(_Picker()),
      ],
    );
    expect(server.asked, isEmpty);
    return container;
  }

  /// Toca [taps] en orden, cada uno por su texto.
  Future<void> tap(WidgetTester tester, List<String> taps) async {
    for (final text in taps) {
      await tapText(tester, text);
    }
  }

  testWidgets('registrar un gasto', (tester) async {
    await open(tester, Routes.addExpense);
    await typeAmount(tester, '50000');
    await tap(tester, ['Registrar gasto', 'Deshacer']);
    expect(server.asked, ['anotar 50000 en bancolombia', 'borrar Gasto']);
  });

  group('un movimiento', () {
    testWidgets('cambia de categoría', (tester) async {
      await open(tester, Routes.transaction('t1'));
      await tap(tester, ['Categoría', 'Salud', 'Deshacer']);
      expect(server.asked, [
        'cambiar t1: mercado a salud',
        'cambiar t1: salud a mercado',
      ]);
    });

    testWidgets('y todos los de ese comercio, con su regla', (tester) async {
      await open(tester, Routes.transaction('t1'));
      await tap(tester, [
        'Categoría',
        'Usar siempre para este comercio',
        'Salud',
        'Deshacer',
      ]);
      expect(server.asked, [
        'regla Éxito Chapinero a salud, con t1',
        'deshacer: regla Éxito Chapinero a salud, con t1',
      ]);
    });

    testWidgets('recibe una nota', (tester) async {
      await open(tester, Routes.transaction('t1'));
      await writeIn(tester, 'Nota', 'Para la semana');
      await tap(tester, ['Guardar nota']);
      expect(server.asked, ['nota de t1: Para la semana']);
    });

    testWidgets('se elimina', (tester) async {
      await open(tester, Routes.transaction('m-1'));
      await tap(tester, ['Eliminar movimiento', 'Deshacer']);
      expect(server.asked, ['borrar m-1', 'deshacer: borrar m-1']);
    });

    testWidgets('no era un ingreso sino un traslado', (tester) async {
      await open(tester, Routes.transaction('t3'));
      await tap(tester, [
        'Fue un traslado entre tus cuentas',
        'Bancolombia',
        'Deshacer',
      ]);
      expect(server.asked, [
        'traslado de t3 a bancolombia',
        'deshacer: traslado de t3 a bancolombia',
      ]);
    });
  });

  group('una regla', () {
    testWidgets('se crea con los movimientos que cambia', (tester) async {
      await open(
        tester,
        Routes.newRuleFor(keyword: 'Rappi', categoryId: 'salidas'),
      );
      await tap(tester, ['Crear regla', 'Deshacer']);
      expect(server.asked, [
        'regla Rappi a salidas, con t19 y t20',
        'deshacer: regla Rappi a salidas, con t19 y t20',
      ]);
    });

    testWidgets('se elimina', (tester) async {
      await open(
        tester,
        Routes.newRuleFor(keyword: 'Rappi', categoryId: 'salidas'),
        prefs: {
          'category_rules': ['{"keyword":"Rappi","categoryId":"salidas"}'],
        },
      );
      await tapNamed(tester, 'Eliminar regla');
      await tap(tester, ['Deshacer']);
      expect(server.asked, [
        'eliminar regla Rappi',
        'deshacer: eliminar regla Rappi',
      ]);
    });
  });

  testWidgets('una cuenta cambia de dueño con sus movimientos', (tester) async {
    await open(tester, Routes.account('nequi'));
    await tap(tester, ['Es personal', 'Negocio', 'Sí, los 12', 'Deshacer']);
    expect(server.asked, [
      'nequi de personal a business, con 12',
      'nequi de business a personal, con 12',
    ]);
  });

  group('un pago fijo', () {
    Future<void> openRent(WidgetTester tester) async {
      final container = await open(tester, Routes.taxes);
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      await tapNamed(tester, RegExp('^Arriendo'));
      await tapText(tester, 'Ya lo pagué');
    }

    testWidgets('se paga desde una cuenta', (tester) async {
      await openRent(tester);
      await tap(tester, ['Bancolombia', 'Deshacer']);
      expect(server.asked, [
        'pagar arriendo desde bancolombia',
        'reabrir 1 de arriendo',
      ]);
    });

    testWidgets('o ya estaba en los movimientos', (tester) async {
      await openRent(tester);
      await tap(tester, ['Ya está en mis movimientos', 'Deshacer']);
      expect(server.asked, [
        'pagar arriendo desde null',
        'reabrir 1 de arriendo',
      ]);
    });
  });

  testWidgets('un extracto se compara, se trae y se deshace', (tester) async {
    await open(tester, Routes.importStatementTo('nequi'));
    await tap(tester, ['Elegir archivo']);
    expect(server.asked, ['comparar 2 en nequi']);
    await tap(tester, ['Importar 2', 'Deshacer la importación']);
    expect(server.asked.skip(1), [
      'importar 2 en nequi',
      'quitar 2',
      'comparar 2 en nequi',
    ]);
    expect(find.text('Importar 2'), findsOneWidget);
  });

  group('una factura', () {
    testWidgets('se cobra', (tester) async {
      await open(tester, Routes.invoice('f-42'));
      await tap(tester, ['Ya me pagaron', 'Daviplata', 'Deshacer']);
      expect(server.asked, [
        'cobrar f-42 en daviplata',
        'deshacer cobro de f-42',
      ]);
    });

    testWidgets('la pagó un depósito', (tester) async {
      await open(tester, Routes.invoice('f-41'));
      await tap(tester, ['Sí, es este pago', 'Deshacer']);
      expect(server.asked, [
        'confirmar f-41:t25',
        'deshacer confirmación f-41:t25',
      ]);
    });

    testWidgets('no la habían pagado', (tester) async {
      await open(tester, Routes.invoice('f-40'));
      await tap(tester, ['Todavía no me pagan', 'Deshacer']);
      expect(server.asked, ['sin pagar f-40', 'deshacer: sin pagar f-40']);
    });

    testWidgets('se elimina', (tester) async {
      await open(tester, Routes.invoice('f-42'));
      await tap(tester, ['Eliminar factura', 'Deshacer']);
      expect(server.asked, ['eliminar f-42', 'devolver f-42']);
    });
  });

  group('lo que se le debe a un proveedor', () {
    const paper = 'Papelería El Norte: Insumos de oficina';

    testWidgets('se paga', (tester) async {
      await open(tester, Routes.bills);
      await tap(tester, [paper, 'Ya le pagué', 'Davivienda', 'Deshacer']);
      expect(server.asked, [
        'pagar b-2 desde davivienda',
        'deshacer pago de b-2',
      ]);
    });

    testWidgets('no se había pagado', (tester) async {
      await open(tester, Routes.bills);
      await tap(tester, [
        'Hosting Colombia: Plan anual',
        'Todavía no le he pagado',
        'Deshacer',
      ]);
      expect(server.asked, ['sin pagar b-0', 'deshacer: sin pagar b-0']);
    });
  });

  group('una cotización', () {
    testWidgets('se acepta', (tester) async {
      await open(tester, Routes.quote('q-3'));
      await tap(tester, ['El cliente la aceptó', 'Deshacer']);
      expect(server.asked, ['aceptar q-3', 'deshacer aceptar q-3']);
    });

    testWidgets('un borrador se envía', (tester) async {
      await open(tester, Routes.quote('q-2'));
      await tap(tester, ['Ya se la envié', 'Deshacer']);
      expect(server.asked, ['q-2 queda sent', 'q-2 queda draft']);
    });
  });

  testWidgets('la factura del mes se registra', (tester) async {
    await open(tester, Routes.invoiceTemplates);
    await tap(tester, ['Cliente Mensual', 'Registrar la de octubre']);
    expect(server.asked, ['registrar 2026-10 de tpl']);
  });
}
