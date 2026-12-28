import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);
  late MockTransactionsRepository repo;
  late List<Transaction> all;

  setUp(() async {
    repo = MockTransactionsRepository(now: () => now, latency: Duration.zero);
    all = await repo.watch().first;
  });

  String name(String id) => switch (id) {
    'nequi' => 'Nequi',
    'bancolombia' => 'Bancolombia',
    _ => id,
  };

  List<Transaction> run(TransactionFilter f, {Scope scope = Scope.all}) =>
      applyFilter(all, f, scope: scope, now: now, accountName: name);

  group('Con años de movimientos', () {
    final many = [
      for (var i = 0; i < 5000; i++)
        Transaction(
          id: 'x$i',
          title: ['Éxito Chapinero', 'Rappi pedido', 'Uber trip'][i % 3],
          amount: 1000 + i,
          kind: TransactionKind.expense,
          accountId: 'nequi',
          categoryId: 'otros',
          ownership: Ownership.personal,
          date: now.subtract(Duration(hours: i * 3)),
        ),
    ];

    test('buscar no vuelve a calcular la cifra ni la gráfica', () {
      final source = TransactionsSource(
        all: many,
        accounts: const [],
        now: now,
      );
      for (final range in DateRange.values) {
        final before = source.view(TransactionFilter(range: range));
        final letters = ['e', 'ex', 'exi', 'exit', 'exito'];
        final watch = Stopwatch()..start();
        for (final q in letters) {
          final view = source.view(TransactionFilter(range: range, query: q));
          expect(view.flow, same(before.flow));
          expect(view.earlier, before.earlier);
        }
        // Tomaba cerca de medio segundo por letra. Con holgura, para que un
        // computador ocupado no la haga fallar.
        expect(
          watch.elapsedMilliseconds / letters.length,
          lessThan(200),
          reason: range.label,
        );
      }
      // Lo que sí la cambia: otro mes, un tipo, una cuenta.
      final here = source.view(const TransactionFilter());
      for (final other in [
        TransactionFilter(month: DateTime(2026, 9)),
        const TransactionFilter(kind: TransactionKind.income),
        const TransactionFilter(accountIds: {'visa'}),
      ]) {
        expect(source.view(other).flow, isNot(same(here.flow)));
        expect(source.view(other).flow.filter.kind, other.kind);
      }
    });

    test('las puntas del período cuentan completas', () {
      const month = TransactionFilter();
      expect(month.covers(DateTime(2026, 10), now), isTrue);
      expect(month.covers(DateTime(2026, 10, 31, 23, 59), now), isTrue);
      expect(month.covers(DateTime(2026, 9, 30, 23, 59), now), isFalse);
      expect(month.covers(DateTime(2026, 11), now), isFalse);
      const last30 = TransactionFilter(range: DateRange.last30);
      // Con hoy son 30 días, ni uno más.
      expect(last30.covers(DateTime(2026, 9, 25), now), isTrue);
      expect(last30.covers(DateTime(2026, 9, 24, 23, 59), now), isFalse);
      expect(last30.covers(now, now), isTrue);
      // [now] es de cuando se abrió la app: lo que se anota después es de hoy.
      expect(last30.covers(DateTime(2026, 10, 24, 15), now), isTrue);
      expect(last30.covers(DateTime(2026, 10, 25), now), isFalse);
    });
  });

  group('Búsqueda', () {
    test('ignora tildes y mayúsculas', () {
      expect(normalizeForSearch('  ÉXITO Chapinero '), 'exito chapinero');
      final r = run(const TransactionFilter(query: 'exito'));
      expect(r.map((t) => t.title), ['Éxito Chapinero']);
    });

    test('encuentra por categoría y por cuenta', () {
      expect(run(const TransactionFilter(query: 'salud')).map((t) => t.title), [
        'Farmatodo Nogal',
      ]);
      expect(
        run(const TransactionFilter(query: 'nequi')).length,
        greaterThanOrEqualTo(3),
      );
    });

    List<String> found(String query) =>
        run(TransactionFilter(query: query)).map((t) => t.title).toList();

    test('las palabras en cualquier orden', () {
      for (final q in ['chapinero exito', 'exito nequi', 'Nequi  éxito']) {
        expect(found(q), ['Éxito Chapinero'], reason: q);
      }
      expect(found('exito visa'), isEmpty);
    });

    test('por valor, escrito como sea', () {
      for (final q in [
        '85400', '85.400', r'$85.400', r'$ 85.400', '85.400,00', r'$85.4', //
        'exito 85.400', '85400 nequi', //
      ]) {
        expect(found(q), ['Éxito Chapinero'], reason: q);
      }
      expect(found('85.401'), isEmpty);
      // El nombre también puede traer números.
      expect(found('calle 100'), ['Terpel Calle 100']);
      // Con el punto puesto, "15.0" no es el comienzo de "150.000".
      expect(found('150'), ['Pago de Juan Pérez']);
      expect(found('15.0'), isEmpty);
    });

    test('un signo suelto todavía no busca nada', () {
      final everything = run(const TransactionFilter()).length;
      for (final q in [r'$', ' ', '.', '-']) {
        expect(found(q), hasLength(everything), reason: '"$q"');
      }
    });

    test('un texto larguísimo no la cuelga', () {
      final clock = Stopwatch()..start();
      found('1 ' * 20000);
      expect(found('9' * 20000), isEmpty);
      expect(found('9.' * 20000), isEmpty);
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  group('Filtros', () {
    test('por tipo', () {
      final r = run(const TransactionFilter(kind: TransactionKind.income));
      expect(r.every((t) => t.kind == TransactionKind.income), isTrue);
      expect(r, isNotEmpty);
    });

    test('este mes no incluye septiembre; al ir a septiembre sí', () {
      final thisMonth = run(const TransactionFilter());
      expect(thisMonth.any((t) => t.title == 'Arriendo septiembre'), isFalse);
      final last = run(
        const TransactionFilter().toMonth(DateTime(2026, 9, 14), now),
      );
      expect(
        last.map((t) => t.title),
        unorderedEquals([
          'Arriendo septiembre',
          'Pago nómina freelance',
          'Netflix',
          'Spotify',
          'Éxito Chapinero',
        ]),
      );
    });

    test('el mes anterior a enero es diciembre del otro año', () {
      final jan = DateTime(2027, 1, 10);
      final december = const TransactionFilter().toMonth(
        monthStart(jan, -1),
        jan,
      );
      expect(december.covers(DateTime(2026, 12, 5), jan), isTrue);
      expect(december.covers(DateTime(2027, 1, 5), jan), isFalse);
    });

    test('el mes actual sigue siendo el actual cuando cambia', () {
      final back = const TransactionFilter()
          .toMonth(DateTime(2026, 9), now)
          .toMonth(now, now);
      expect(back.month, isNull);
      // Con Inti abierta desde octubre, el 3 de noviembre se ve noviembre.
      expect(back.covers(DateTime(2026, 11, 3), DateTime(2026, 11, 3)), isTrue);
    });

    test('los últimos 30 días cruzan de un mes a otro', () {
      final r = run(const TransactionFilter(range: DateRange.last30));
      expect(r.any((t) => t.title == 'Arriendo septiembre'), isTrue);
      expect(r.any((t) => t.date.isBefore(DateTime(2026, 9, 25))), isFalse);
    });

    test('por cuenta y categoría a la vez', () {
      final r = run(
        const TransactionFilter(
          range: DateRange.all,
          accountIds: {'bancolombia'},
          categoryIds: {'salud'},
        ),
      );
      expect(r.map((t) => t.title), ['Farmatodo Nogal']);
    });

    test('un traslado es de las dos cuentas', () {
      final moved = all
          .firstWhere((t) => t.id == 't7')
          .copyWith(needsReview: false, counterpartId: () => 'nequi');
      for (final id in ['bancolombia', 'nequi']) {
        expect(
          TransactionFilter(accountIds: {id}).picks(moved, now),
          isTrue,
          reason: id,
        );
      }
      expect(
        const TransactionFilter(accountIds: {'visa'}).picks(moved, now),
        isFalse,
      );
    });

    test('respeta la vista', () {
      final r = run(const TransactionFilter(), scope: Scope.business);
      expect(r.every((t) => t.ownership == Ownership.business), isTrue);
    });

    test('cuenta los filtros de la hoja', () {
      expect(const TransactionFilter().sheetCount, 0);
      expect(
        const TransactionFilter(
          range: DateRange.all,
          accountIds: {'nequi'},
        ).sheetCount,
        2,
      );
      expect(const TransactionFilter(query: 'x').isDefault, isFalse);
    });

    test('quitar los filtros no cambia de mes', () {
      final f = TransactionFilter(
        month: DateTime(2026, 9),
        query: 'exito',
        kind: TransactionKind.expense,
        categoryIds: const {'mercado'},
      ).cleared;
      expect(f.isPartial, isFalse);
      expect(f.monthOn(now), DateTime(2026, 9));
    });
  });

  test('los totales apartan los traslados', () {
    final t = FlowTotals.of(run(const TransactionFilter()));
    final transfers = run(
      const TransactionFilter(kind: TransactionKind.transfer),
    );
    expect(transfers, isNotEmpty);
    expect(t.moved, 420000);
    // Ingresos de octubre: 2.500.000 + 150.000 + 1.850.000 + 1.071.000.
    expect(t.income, 5571000);
    expect(
      t.expense,
      // Los de siempre + dos Rappi + la cuota de manejo.
      85400 + 18500 + 142000 + 75000 + 63200 + 38900 + 32000 + 32000 + 24900,
    );
  });

  test('agrupa por día del más reciente al más antiguo', () {
    final groups = groupByDay(run(const TransactionFilter()), now);
    expect(groups.first.label, 'Hoy');
    expect(groups[1].label, 'Ayer');
    expect(groups.first.items.length, 3);
    for (final g in groups) {
      for (var i = 1; i < g.items.length; i++) {
        expect(g.items[i - 1].date.isAfter(g.items[i].date), isTrue);
      }
    }
  });

  group('Repositorio', () {
    test('actualiza y emite el cambio', () async {
      final next = repo.watch().skip(1).first;
      final t1 = all.firstWhere((t) => t.id == 't1');
      await repo.update(t1.copyWith(categoryId: 'salud', note: 'Mercado mes'));
      final updated = (await next).firstWhere((t) => t.id == 't1');
      expect(updated.categoryId, 'salud');
      expect(updated.note, 'Mercado mes');
    });

    test('una nota vacía se borra', () {
      final t = all.first.copyWith(note: 'algo').copyWith(note: '   ');
      expect(t.note, isNull);
    });

    test('no deja borrar movimientos del banco', () async {
      expect(() => repo.delete('t1'), throwsStateError);
    });
  });
}
