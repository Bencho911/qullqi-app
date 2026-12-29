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
      expect(flow.bars[23].amount, 85400);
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
      expect(PeriodFlow.of(all, searching, now).value, 511900);
    });
  });

  group('El nombre de un traslado', () {
    test('lo anotado como gasto dice de dónde a dónde fue', () async {
      final own = await accounts.watch().first;
      String name(String title, {TransactionSource? source, String? to}) =>
          movementName(
            tx(
              title,
              60000,
              now,
              kind: TransactionKind.transfer,
              source: source ?? TransactionSource.manual,
            ).copyWith(counterpartId: () => to),
            own,
          );
      for (final title in ['Gasto', 'Gasto en efectivo', 'Mercado']) {
        expect(name(title, to: 'bancolombia'), 'De Nequi a Bancolombia');
      }
      // Sin saber a dónde fue, al menos dice qué es.
      expect(name('Gasto'), 'Traslado');
      // Lo que escribió la persona o el banco ya dice qué fue.
      expect(name('Gastos de la finca', to: 'visa'), 'Gastos de la finca');
      expect(
        name('Retiro cajero', to: 'visa', source: TransactionSource.synced),
        'Retiro cajero',
      );
      // Mientras sea un gasto, se llama como se anotó.
      final expense = tx('Gasto', 1, now, source: TransactionSource.manual);
      expect(movementName(expense, own), 'Gasto');
    });
  });

  group('La cifra es de lo que se pidió ver', () {
    String nameOf(String id) => switch (id) {
      'nequi' => 'Nequi',
      'davivienda' => 'Davivienda',
      'visa' => 'Tarjeta Visa',
      _ => id,
    };
    PeriodFlow of(TransactionFilter f) =>
        PeriodFlow.of(all, f, now, accountName: nameOf);

    test('una categoría', () {
      final flow = of(const TransactionFilter(categoryIds: {'mercado'}));
      expect(flow.title, 'Gastaste en Mercado en octubre');
      expect(flow.value, 85400);
      expect(flow.caption, 'Hasta hoy, en un gasto.');
      // La gráfica es de lo mismo: solo hay gasto hoy.
      expect(flow.bars.where((b) => b.amount > 0).single.amount, 85400);
      expect(
        flow.spoken,
        'Gastaste un solo día. El más alto fue el 24 de octubre, con 85.400 '
        'pesos.',
      );
    });

    test('una cuenta: también dice lo que entró', () {
      final flow = of(const TransactionFilter(accountIds: {'nequi'}));
      expect(flow.title, 'Gastaste con Nequi en octubre');
      expect(flow.value, 85400 + 32000 + 32000);
      expect(
        flow.caption,
        r'Hasta hoy entraron $150.000. Pasaste $120.000 a otras cuentas.',
      );
      expect(flow.place, 'Nequi');
    });

    test('una cuenta: dice cuánto es de la otra parte de la plata', () {
      final list = [
        tx('Mercado', 100000, now),
        tx('Papelería', 77000, now).copyWith(ownership: Ownership.business),
        tx(
          'Entre mis cuentas',
          50000,
          now,
          kind: TransactionKind.transfer,
        ).copyWith(ownership: Ownership.business),
      ];
      PeriodFlow of(Ownership owner) => PeriodFlow.of(
        list,
        const TransactionFilter(),
        now,
        within: 'nequi',
        owner: owner,
      );
      expect(of(Ownership.personal).value, 177000);
      expect(
        of(Ownership.personal).caption,
        startsWith(r'Incluye $77.000 del negocio. Hasta hoy'),
      );
      expect(
        of(Ownership.personal).cardCaption,
        r'Incluye $77.000 del negocio. Hasta hoy, en 2 gastos.',
      );
      expect(
        of(Ownership.business).caption,
        startsWith(r'Incluye $100.000 personales. Hasta hoy'),
      );
    });

    test('una cuenta: los traslados también le cambian la plata', () {
      final cash = tx(
        'Retiro',
        60000,
        now,
        kind: TransactionKind.transfer,
      ).copyWith(counterpartId: () => 'efectivo');
      PeriodFlow at(String? id, List<Transaction> list) =>
          PeriodFlow.of(list, const TransactionFilter(), now, within: id);
      // Salió de Nequi y llegó al efectivo.
      expect(
        at('efectivo', [cash]).caption,
        r'Hasta hoy entraron $60.000 de tus otras cuentas.',
      );
      expect(at('efectivo', [cash]).change, 60000);
      expect(
        at('nequi', [cash]).caption,
        r'Hasta hoy no ha entrado plata. Pasaste $60.000 a otras cuentas.',
      );
      expect(at('nequi', [cash]).change, -60000);
      final pay = tx(
        'Pago',
        40000,
        now,
        kind: TransactionKind.income,
        account: 'efectivo',
      );
      expect(
        at('efectivo', [cash, pay]).caption,
        r'Hasta hoy entraron $100.000, contando traslados.',
      );
      // Entre todas, o entre las dos que se miran, no se movió nada.
      expect(at(null, [cash]).caption, 'Hasta hoy no ha entrado plata.');
      final both = PeriodFlow.of(
        [cash],
        const TransactionFilter(accountIds: {'nequi', 'efectivo'}),
        now,
      );
      expect((both.movedIn, both.movedOut), (0, 0));
    });

    test('todo junto, con cualquier fecha', () {
      final flow = of(
        const TransactionFilter(
          range: DateRange.all,
          accountIds: {'nequi'},
          categoryIds: {'mercado'},
        ),
      );
      expect(flow.title, 'Gastaste en Mercado con Nequi desde julio');
      expect(flow.value, 85400 + 35000 * 3);
      expect(flow.bars, hasLength(4));
      expect(
        of(const TransactionFilter(range: DateRange.last30)).title,
        'Gastaste en los últimos 30 días',
      );
    });

    test('los ingresos son lo que entró, y los traslados, lo que pasaste', () {
      final income = of(
        const TransactionFilter(
          kind: TransactionKind.income,
          accountIds: {'nequi'},
        ),
      );
      expect(income.title, 'Entraron a Nequi en octubre');
      expect((income.value, income.count), (150000, 1));
      expect(income.caption, 'Hasta hoy, en un ingreso.');
      final moved = of(const TransactionFilter(kind: TransactionKind.transfer));
      expect(moved.title, 'Pasaste entre tus cuentas en octubre');
      expect((moved.value, moved.count), (420000, 2));
      expect(moved.caption, 'Hasta hoy, en 2 traslados.');
      expect(
        of(
          const TransactionFilter(
            kind: TransactionKind.transfer,
            accountIds: {'nequi'},
          ),
        ).title,
        'Pasaste entre Nequi y tus otras cuentas en octubre',
      );
    });

    test('en una categoría donde solo entra plata, dice cuánta entró', () {
      final flow = of(const TransactionFilter(categoryIds: {'honorarios'}));
      expect(flow.title, 'Entraron por Honorarios en octubre');
      expect(flow.value, 5421000);
    });

    test('con muchos, los nombres no caben en el título', () {
      expect(
        of(const TransactionFilter(categoryIds: {'mercado', 'salud'})).title,
        'Gastaste en Mercado y Salud en octubre',
      );
      expect(
        of(
          const TransactionFilter(
            categoryIds: {'mercado', 'salud', 'hogar'},
            accountIds: {'nequi', 'visa'},
          ),
        ).title,
        'Gastaste en 3 categorías con Nequi y Tarjeta Visa en octubre',
      );
      // "Cafés y salidas y Salud" se enreda.
      expect(
        of(const TransactionFilter(categoryIds: {'salidas', 'salud'})).title,
        'Gastaste en 2 categorías en octubre',
      );
    });

    test('lo que está por revisar no suma, y se dice cuántos son', () {
      final list = [
        tx('Pago tarjeta', 900000, now, review: true),
        tx('Traslado a Nequi', 250000, now, review: true),
        tx('Restaurante', 80000, now),
      ];
      final flow = PeriodFlow.of(list, const TransactionFilter(), now);
      expect(flow.value, 80000);
      expect(
        flow.caption,
        'Hasta hoy no ha entrado plata. Sin contar 2 por revisar.',
      );
      // Los que ya vienen como traslado nunca sumaron: no se mencionan.
      expect(
        PeriodFlow.of(all, const TransactionFilter(), now).caption,
        isNot(contains('por revisar')),
      );
    });

    test('sin nada que contar no inventa', () {
      final flow = of(const TransactionFilter(categoryIds: {'hogar'}));
      expect((flow.value, flow.caption), (0, 'Hasta hoy no hay nada.'));
      expect(flow.spoken, 'Sin gastos en octubre.');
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
      final ledger = LocalLedger(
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
      final ledger = LocalLedger(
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
    // Ni el que después trajo el banco: es el mismo, y lo cobró una vez.
    final brought = [
      twice.first,
      tx('Tienda', 20000, DateTime(2026, 10, 24, 11)),
    ];
    expect(detectAnomalies(brought, now), isEmpty);
    // Si lo trae el banco, sí, y dice cuál es el otro.
    final charged = [
      for (final h in [9, 10]) tx('Tienda', 20000, DateTime(2026, 10, 24, h)),
    ];
    final found = detectAnomalies(charged, now).single;
    expect(found.kind, AnomalyKind.duplicate);
    expect(found.twin!.date.hour, 9);
  });

  test('con varios años de movimientos los avisos salen enseguida', () {
    final now = DateTime(2026, 10, 24, 14);
    final years = [
      for (var i = 0; i < 5000; i++)
        Transaction(
          id: 'v$i',
          title: 'Tienda ${i % 90} Calle ${i % 7}',
          amount: 10000 + i % 500,
          kind: TransactionKind.expense,
          accountId: 'bancolombia',
          categoryId: Categories.groceries.id,
          ownership: Ownership.personal,
          date: now.subtract(Duration(hours: i * 2)),
        ),
    ];
    final watch = Stopwatch()..start();
    detectAnomalies(years, now);
    // Antes comparaba cada gasto con todos los demás: más de cuatro segundos.
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
