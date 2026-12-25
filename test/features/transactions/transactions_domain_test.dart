import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/category_suggestion.dart';
import 'package:inti/features/transactions/domain/merchant_history.dart';
import 'package:inti/features/transactions/domain/period_flow.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';

/// Cuentas que fallan al ajustar el saldo.
class _BrokenBalances extends MockAccountsRepository {
  _BrokenBalances({required super.now}) : super(latency: Duration.zero);

  @override
  Future<void> applyDelta(String accountId, int delta) async =>
      throw Exception('sin respuesta');
}

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);
  late MockTransactionsRepository repo;
  late MockAccountsRepository accounts;
  late List<Transaction> all;

  setUp(() async {
    repo = MockTransactionsRepository(now: () => now, latency: Duration.zero);
    accounts = MockAccountsRepository(now: () => now, latency: Duration.zero);
    all = await repo.watch().first;
  });

  Transaction byId(String id) => all.firstWhere((t) => t.id == id);

  Transaction tx(
    String title,
    int amount,
    DateTime date, {
    TransactionKind kind = TransactionKind.expense,
    String account = 'nequi',
    TransactionSource source = TransactionSource.synced,
    bool review = false,
  }) => Transaction(
    id: '$title$amount$date',
    title: title,
    amount: amount,
    kind: kind,
    accountId: account,
    categoryId: 'otros',
    ownership: Ownership.personal,
    date: date,
    source: source,
    needsReview: review,
  );

  group('El período', () {
    test('un día por barra, con el sol en hoy', () {
      final flow = PeriodFlow.of(all, const TransactionFilter(), now);
      expect(flow.bars, hasLength(31));
      expect(flow.today, 23);
      expect(flow.bars[23].spent, 85400);
      expect(flow.highest, 299500);
      expect(flow.title, 'Gastaste en octubre');
      expect(flow.caption, r'Hasta hoy entraron $5.571.000.');
      expect(
        flow.spoken,
        'Gastaste en 5 días. El más alto fue el 23 de octubre, con 299.500 '
        'pesos.',
      );
    });

    test('un mes que ya pasó no tiene sol y dice que es completo', () {
      final flow = PeriodFlow.of(
        all,
        TransactionFilter(month: DateTime(2026, 9)),
        now,
      );
      expect(flow.bars, hasLength(30));
      expect(flow.today, isNull);
      expect(flow.caption, r'En todo el mes entraron $2.500.000.');
    });

    test('todo el historial va por meses y dice desde cuándo', () {
      final flow = PeriodFlow.of(
        all,
        const TransactionFilter(range: DateRange.all),
        now,
      );
      expect(flow.title, 'Gastaste desde julio');
      expect(flow.bars, hasLength(4));
      expect(flow.today, 3);
    });

    test('sin movimientos no inventa nada', () {
      final flow = PeriodFlow.of(const [], const TransactionFilter(), now);
      expect(flow.totals.expense, 0);
      expect(flow.caption, 'Hasta hoy no ha entrado plata.');
      expect(flow.spoken, 'Sin gastos en octubre.');
    });

    test('en una tarjeta no entra plata: dice cuántos gastos', () {
      PeriodFlow visa(DateTime? month) => PeriodFlow.of(
        all.where((t) => t.accountId == 'visa'),
        TransactionFilter(month: month),
        now,
      );
      expect(visa(null).cardCaption, 'Hasta hoy, en 3 gastos.');
      expect(
        visa(DateTime(2026, 9)).cardCaption,
        'En todo el mes, en un gasto.',
      );
      expect(
        visa(DateTime(2026, 2)).cardCaption,
        'En todo el mes no gastaste con ella.',
      );
    });

    test('la cifra no cambia al buscar', () {
      const searching = TransactionFilter(query: 'rappi');
      expect(PeriodFlow.of(all, searching, now).totals.expense, 511900);
    });
  });

  group('Las otras veces en el mismo sitio', () {
    test('dice cuál es esta y si es la más alta', () {
      final h = MerchantHistory.of(byId('t1'), all)!;
      expect(h.visits.map((t) => t.amount), [35000, 35000, 35000, 85400]);
      expect(h.current, 3);
      expect(h.spoken, contains('Este es el más alto.'));
    });

    test('la primera vez no hay con qué comparar', () {
      expect(MerchantHistory.of(byId('t4'), all), isNull);
    });

    test('lo anotado sin comercio no se agrupa', () {
      final list = [
        for (var d = 1; d < 4; d++)
          tx(
            'Gasto en efectivo',
            10000,
            DateTime(2026, 10, d),
            source: TransactionSource.manual,
          ),
      ];
      expect(MerchantHistory.of(list.last, list), isNull);
    });

    test('con muchas, solo las cercanas a esta', () {
      final list = [
        for (var d = 1; d <= 28; d++)
          tx('Tostao', 5000 + d, DateTime(2026, 9, d)),
      ];
      final h = MerchantHistory.of(list[27], list)!;
      expect(h.total, 28);
      expect(h.visits, hasLength(12));
      expect(h.visits[h.current].amount, 5028);
    });
  });

  group('Categoría sugerida', () {
    CategorySuggestion? suggest(
      String title, {
      List<CategoryRule> rules = const [],
    }) => suggestCategory(
      title,
      kind: TransactionKind.expense,
      rules: rules,
      history: all,
    );

    test('manda la regla de la persona', () {
      const rule = CategoryRule(keyword: 'Netflix', categoryId: 'hogar');
      expect(suggest('Netflix', rules: [rule])!.categoryId, 'hogar');
    });

    test('después, la última vez en ese comercio', () {
      final s = suggest('Farmatodo Nogal')!;
      expect(s.categoryId, 'salud');
      expect(s.why, 'La misma de la última vez');
    });

    test('y si es conocido, la suya', () {
      expect(suggest('Uber')!.categoryId, 'transporte');
      expect(suggest('Ferretería La Esquina'), isNull);
      expect(suggest('  '), isNull);
    });
  });

  group('Traslados', () {
    test('reconoce las dos cuentas en el texto del banco', () async {
      final own = await accounts.watch().first;
      final g = TransferGuess.of(byId('t7'), own);
      expect(g.from!.id, 'bancolombia');
      expect(g.to!.id, 'nequi');
    });

    test('un pago de tarjeta es a la tarjeta, no a la cuenta', () async {
      final own = await accounts.watch().first;
      final g = TransferGuess.of(
        tx('Pago Tarjeta Visa', 200000, now, review: true),
        own,
      );
      expect(g.from!.id, 'nequi');
      expect(g.to!.id, 'visa');
    });

    test('si no lo fue, vuelve a contar como lo que era', () {
      final expense = resolveTransfer(byId('t7'), isTransfer: false);
      expect(expense.kind, TransactionKind.expense);
      expect(expense.needsReview, isFalse);
      final income = resolveTransfer(
        tx('Abono', 1, now, kind: TransactionKind.income, review: true),
        isTransfer: false,
      );
      expect(income.kind, TransactionKind.income);
    });
  });

  group('Guardar sin dejar nada a medias', () {
    test('si no se ajusta el saldo, el movimiento tampoco queda', () async {
      final ledger = Ledger(
        transactions: repo,
        accounts: _BrokenBalances(now: () => now),
        now: () => now,
      );
      final before = (await repo.watch().first).length;
      await expectLater(
        ledger.record(
          kind: TransactionKind.expense,
          amount: 50000,
          accountId: 'nequi',
          categoryId: 'mercado',
          ownership: Ownership.personal,
        ),
        throwsException,
      );
      expect(await repo.watch().first, hasLength(before));
    });

    test('deshacer un borrado devuelve el movimiento y el saldo', () async {
      final ledger = Ledger(
        transactions: repo,
        accounts: accounts,
        now: () => now,
      );
      Future<int> balance() async => (await accounts.watch().first)
          .firstWhere((a) => a.id == 'nequi')
          .balance;
      final t = await ledger.record(
        kind: TransactionKind.expense,
        amount: 50000,
        accountId: 'nequi',
        categoryId: 'mercado',
        ownership: Ownership.personal,
        date: DateTime(2026, 10, 20),
      );
      expect(t.date, DateTime(2026, 10, 20));
      await ledger.remove(t);
      expect(await balance(), 850000);
      await ledger.restore(t);
      expect(await balance(), 800000);
      expect((await repo.watch().first).map((t) => t.id), contains(t.id));
    });

    test('muchos entran de una sola vez, con avance', () async {
      var changes = 0;
      final sub = repo.watch().listen((_) => changes++);
      await Future<void>.delayed(Duration.zero);
      final before = changes;
      final steps = <int>[];
      await repo.addAll([
        for (var i = 0; i < 120; i++)
          tx('Compra $i', 1000 + i, DateTime(2026, 9, 1 + i % 28)),
      ], onProgress: steps.add);
      await Future<void>.delayed(Duration.zero);
      expect(steps, [50, 100, 120]);
      expect(changes - before, 1, reason: 'la app se recalcula una vez');
      final list = await repo.watch().first;
      for (var i = 1; i < list.length; i++) {
        expect(list[i - 1].date.isBefore(list[i].date), isFalse);
      }
      await sub.cancel();
    });
  });

  test('lo anotado a mano no es un cobro repetido', () {
    final twice = [
      for (final h in [9, 10])
        tx(
          'Tienda',
          20000,
          DateTime(2026, 10, 24, h),
          source: TransactionSource.manual,
        ),
    ];
    expect(detectAnomalies(twice, now), isEmpty);
    // Si lo trae el banco, sí, y dice cuál es el otro.
    final charged = [
      for (final h in [9, 10]) tx('Tienda', 20000, DateTime(2026, 10, 24, h)),
    ];
    final found = detectAnomalies(charged, now).single;
    expect(found.kind, AnomalyKind.duplicate);
    expect(found.twin!.date.hour, 9);
  });
}
