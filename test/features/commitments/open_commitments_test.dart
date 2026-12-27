import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/commitments/domain/open_commitments.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

final _rent = Commitment(
  id: 'arriendo',
  title: 'Arriendo',
  amount: 1200000,
  due: DateTime(2026, 11),
  ownership: Ownership.personal,
  kind: CommitmentKind.bill,
);

Transaction _spend(
  String title,
  int amount,
  DateTime date, {
  Ownership ownership = Ownership.personal,
  bool review = false,
  String? id,
}) => Transaction(
  id: id ?? '$title-$date',
  title: title,
  amount: amount,
  kind: TransactionKind.expense,
  accountId: 'bancolombia',
  categoryId: Categories.home.id,
  ownership: ownership,
  date: date,
  needsReview: review,
);

/// Los vencimientos que siguen por pagar de [c] el día [now].
List<DateTime> _open(
  List<Transaction> txs, {
  DateTime? now,
  Set<String> settled = const {},
  Commitment? c,
}) => [
  for (final o in openCycles(
    c ?? _rent,
    transactions: txs,
    settled: settled,
    now: now ?? DateTime(2026, 10, 24),
  ))
    o.due,
];

DateTime _due(List<Transaction> txs, {Set<String> settled = const {}}) =>
    _open(txs, settled: settled).first;

void main() {
  group('Un pago fijo', () {
    test('sin pagar sigue en su fecha', () {
      expect(_due(const []), DateTime(2026, 11));
      // El del mes pasado no paga el de este.
      expect(
        _due([_spend('Arriendo septiembre', 1200000, DateTime(2026, 9, 28))]),
        DateTime(2026, 11),
      );
    });

    test('al anotar el gasto, pasa al mes siguiente', () {
      expect(
        _due([_spend('Arriendo', 1200000, DateTime(2026, 10, 24))]),
        DateTime(2026, 12),
      );
      expect(
        _due([
          _spend('Arriendo octubre apto 301', 1250000, DateTime(2026, 11, 5)),
        ]),
        DateTime(2026, 12),
      );
    });

    test('otro valor, otro nombre u otra vista no lo pagan', () {
      final day = DateTime(2026, 10, 30);
      expect(
        _due([
          _spend('Arriendo parqueadero', 150000, day),
          _spend('Mercado', 1200000, day),
          _spend('Arriendo', 1200000, day, ownership: Ownership.business),
          _spend('Arriendo', 1200000, day, review: true),
        ]),
        DateTime(2026, 11),
      );
    });

    test('se puede dar por hecho sin anotar el gasto', () {
      final cycle = paymentCycle('arriendo', DateTime(2026, 11));
      expect(_due(const [], settled: {cycle}), DateTime(2026, 12));
    });

    test('dos meses seguidos pagados lo dejan en el tercero', () {
      expect(
        _due([
          _spend('Arriendo', 1200000, DateTime(2026, 10, 30)),
          _spend('Arriendo', 1200000, DateTime(2026, 11, 28)),
        ]),
        DateTime(2027),
      );
    });

    test('lo que vence el 31 cae en el último día de cada mes', () {
      final c = Commitment(
        id: 'x',
        title: 'X',
        amount: 1,
        due: DateTime(2026, 1, 31),
        ownership: Ownership.personal,
        kind: CommitmentKind.bill,
      );
      expect(c.inMonths(1).due, DateTime(2026, 2, 28));
      expect(c.inMonths(2).due, DateTime(2026, 3, 31));
      expect(c.inMonths(12).due, DateTime(2027, 1, 31));
      // También contando desde el mes corto.
      expect(c.inMonths(1).inMonths(1).due, DateTime(2026, 3, 31));
    });
  });

  group('Un gasto paga un solo mes, llegue cuando llegue', () {
    for (final day in [2, 10, 14, 15, 16, 18, 25, 30]) {
      final now = DateTime(2026, 11, day, 9);

      test('"Ya lo pagué" el $day de noviembre', () {
        final paid = _spend(
          'Arriendo',
          1200000,
          now,
          id: paymentMovementId(_rent),
        );
        expect(_open([paid], now: now), [DateTime(2026, 12)]);
      });

      test('"Ya está en mis movimientos" el $day de noviembre', () {
        expect(
          _open(
            [_spend('Arriendo', 1200000, now)],
            now: now,
            settled: {settledKey(_rent, now)},
          ),
          [DateTime(2026, 12)],
        );
      });
    }

    test('dado por hecho, no se queda con el pago del mes siguiente', () {
      // Lo dijo en octubre; el de diciembre lo anotó antes de su fecha.
      final said = {settledKey(_rent, DateTime(2026, 10, 24))};
      final now = DateTime(2026, 11, 28);
      expect(
        _open([_spend('Arriendo', 1200000, now)], now: now, settled: said),
        [DateTime(2027)],
      );
      // Y así cada mes.
      final december = _rent.inMonths(1);
      final later = DateTime(2026, 12, 29);
      expect(
        _open(
          [_spend('Arriendo', 1200000, later)],
          now: later,
          settled: {...said, settledKey(december, DateTime(2026, 11, 28))},
        ),
        [DateTime(2027, 2)],
      );
    });

    test(
      'lo que se anota después de decirlo, el mismo día, es del que sigue',
      () {
        final now = DateTime(2026, 11, 28, 9);
        final next = Transaction(
          id: 'm',
          title: 'Arriendo',
          amount: 1200000,
          kind: TransactionKind.expense,
          accountId: 'bancolombia',
          categoryId: Categories.home.id,
          ownership: Ownership.personal,
          date: now.add(const Duration(minutes: 2)),
          source: TransactionSource.manual,
        );
        expect(_open([next], now: now, settled: {settledKey(_rent, now)}), [
          DateTime(2027),
        ]);
      },
    );

    test('el banco que trae el mismo pago días después no cierra otro mes', () {
      final now = DateTime(2026, 11, 18, 9);
      final paid = _spend(
        'Arriendo',
        1200000,
        DateTime(2026, 11, 17, 9),
        id: paymentMovementId(_rent),
      );
      final copy = _spend('Arriendo', 1200000, now);
      expect(_open([paid, copy], now: now), [DateTime(2026, 12)]);
      expect(
        _open(
          [copy],
          now: now,
          settled: {settledKey(_rent, DateTime(2026, 11, 17))},
        ),
        [DateTime(2026, 12)],
      );
    });

    test('las respuestas de antes, sin el día, siguen valiendo', () {
      final now = DateTime(2026, 11, 10);
      final old = {paymentCycle('arriendo', _rent.due)};
      expect(_open(const [], now: now, settled: old), [DateTime(2026, 12)]);
      expect(settles(old.single, _rent), isTrue);
      expect(settles(settledKey(_rent, now), _rent), isTrue);
      expect(settles(settledKey(_rent, now), _rent.inMonths(1)), isFalse);
    });

    test(
      'anotado a mano con dos semanas de retraso, no se resta dos veces',
      () {
        for (final day in [11, 12, 15, 16]) {
          final now = DateTime(2026, 11, day, 9);
          expect(_open([_spend('Arriendo', 1200000, now)], now: now), [
            DateTime(2026, 12),
          ], reason: 'el $day de noviembre');
        }
      },
    );

    test('de dos pagos parecidos, cierra solo el que se llama así', () {
      Commitment phone(String id, String title, int day) => Commitment(
        id: id,
        title: title,
        amount: 60000,
        due: DateTime(2026, 10, day),
        ownership: Ownership.personal,
        kind: CommitmentKind.bill,
      );
      List<String> left(List<Transaction> txs) => [
        for (final c in openCommitments(
          fixed: [
            phone('yo', 'Celular Claro', 28),
            phone('mama', 'Celular Claro de mamá', 30),
          ],
          transactions: txs,
          invoices: const [],
          bills: const [],
          settled: const {},
          now: DateTime(2026, 10, 24),
        ))
          if (c.due.month == 10) c.id,
      ];
      final day = DateTime(2026, 10, 24);
      expect(left(const []), ['yo', 'mama']);
      expect(left([_spend('Celular Claro', 60000, day)]), ['mama']);
      expect(left([_spend('Celular Claro de mamá', 60000, day)]), ['yo']);
      // Si el banco les dice igual a los dos, el valor dice cuál es.
      final claro = [
        for (final (id, title, amount) in [
          ('celular', 'Claro', 60000),
          ('hogar', 'Claro hogar', 120000),
        ])
          Commitment(
            id: id,
            title: title,
            amount: amount,
            due: DateTime(2026, 10, 28),
            ownership: Ownership.personal,
            kind: CommitmentKind.bill,
          ),
      ];
      expect(
        [
          for (final c in openCommitments(
            fixed: claro,
            transactions: [_spend('Claro', 120000, day)],
            invoices: const [],
            bills: const [],
            settled: const {},
            now: day,
          ))
            if (c.due.month == 10) c.id,
        ],
        ['celular'],
      );
      // Con un nombre que sirve para los dos, paga uno.
      expect(left([_spend('Claro', 60000, day)]), hasLength(1));
      expect(
        left([
          _spend('Claro', 60000, day),
          _spend('Claro', 60000, day, id: 'b'),
        ]),
        isEmpty,
      );
    });
  });

  group('Mientras un mes está vencido', () {
    test('el que vence en los próximos 30 días también cuenta', () {
      expect(_open(const [], now: DateTime(2026, 10, 31)), [
        DateTime(2026, 11),
      ]);
      for (final day in [1, 2, 20]) {
        expect(_open(const [], now: DateTime(2026, 11, day)), [
          DateTime(2026, 11),
          DateTime(2026, 12),
        ], reason: 'el $day de noviembre');
      }
    });

    test('pagarlo deja el que sigue: el disponible no baja otra vez', () {
      final now = DateTime(2026, 11, 2);
      final paid = _spend(
        'Arriendo',
        1200000,
        now,
        id: paymentMovementId(_rent),
      );
      expect(_open([paid], now: now), [DateTime(2026, 12)]);
    });

    test('ninguno desaparece sin que la persona lo diga', () {
      final now = DateTime(2027, 1, 20);
      final all = [
        DateTime(2026, 11),
        DateTime(2026, 12),
        DateTime(2027),
        DateTime(2027, 2),
      ];
      expect(_open(const [], now: now), all);
      // Pagar uno deja los demás; decir que ya están todos, solo el que sigue.
      final first = _spend(
        'Arriendo',
        1200000,
        now,
        id: paymentMovementId(_rent),
      );
      expect(_open([first], now: now), all.sublist(1));
      expect(
        _open(
          const [],
          now: now,
          settled: {
            for (var n = 0; n < 3; n++) settledKey(_rent.inMonths(n), now),
          },
        ),
        [DateTime(2027, 2)],
      );
    });
  });

  group('IVA', () {
    final invoice = Invoice(
      id: 'f1',
      client: 'Estudio Alameda',
      number: 'F-1',
      base: 1000000,
      chargesIva: true,
      issued: DateTime(2026, 10, 10),
      due: DateTime(2026, 11, 10),
    );

    List<Commitment> on(
      DateTime now, {
      Set<String> settled = const {},
      List<Transaction> txs = const [],
      List<Invoice>? invoices,
    }) => openCommitments(
      fixed: const [],
      transactions: txs,
      invoices: invoices ?? [invoice],
      bills: const [],
      settled: settled,
      now: now,
    );

    // También pasado el mes en que se paga: si desapareciera solo, la plata de
    // la DIAN volvería a verse disponible.
    for (final day in [
      DateTime(2026, 10, 31),
      DateTime(2026, 11),
      DateTime(2026, 11, 12),
      DateTime(2026, 11, 13),
      DateTime(2026, 11, 30),
      DateTime(2026, 12),
      DateTime(2027, 1, 5),
      DateTime(2027, 6),
    ]) {
      test('el ${day.day}/${day.month} se sigue restando', () {
        final open = on(day);
        expect(open.single.id, 'iva:2026-9');
        expect(open.single.amount, 190000);
        expect(open.single.due, DateTime(2026, 11, 12));
      });
    }

    test('una factura vieja que se anota después no trae una deuda', () {
      Invoice august({DateTime? registeredOn}) => Invoice(
        id: 'f0',
        client: 'Tienda Ruda',
        number: 'F-0',
        base: 1000000,
        chargesIva: true,
        issued: DateTime(2026, 8, 10),
        due: DateTime(2026, 9, 10),
        registeredOn: registeredOn,
      );
      final now = DateTime(2026, 10, 24);
      // Su IVA se declaró en septiembre, por fuera de Inti.
      expect(
        on(now, invoices: [august(registeredOn: DateTime(2026, 10, 20))]),
        isEmpty,
      );
      // La que ya estaba anotada, sí.
      expect(
        on(
          now,
          invoices: [august(registeredOn: DateTime(2026, 8, 11))],
        ).single.id,
        'iva:2026-7',
      );
    });

    test('"Ya lo pagué" lo cierra, con el gasto anotado o sin él', () {
      final now = DateTime(2026, 11, 5);
      final c = on(now).single;
      expect(on(now, settled: {paymentCycle(c.id, c.due)}), isEmpty);
      expect(on(now, settled: {settledKey(c, now)}), isEmpty);
      expect(
        on(DateTime(2027, 1, 5), settled: {paymentCycle(c.id, c.due)}),
        isEmpty,
      );
      final paid = _spend(
        c.title,
        c.amount,
        now,
        ownership: Ownership.business,
        id: paymentMovementId(c),
      );
      expect(on(now, txs: [paid]), isEmpty);
      // Y ese pago no trae IVA para descontar del siguiente.
      expect(
        IvaEstimate.forPeriod(const [], [paid], ivaPeriod(now)).deductible,
        0,
      );
    });

    test('en enero se paga el de noviembre y diciembre', () {
      final periods = openIvaPeriods(DateTime(2027, 1, 5));
      expect(periods.map((p) => p.label), [
        'noviembre y diciembre',
        'enero y febrero',
      ]);
      expect(periods.first.due, DateTime(2027, 1, 12));
    });

    test('en el segundo mes del bimestre solo está el que va corriendo', () {
      expect(openIvaPeriods(DateTime(2026, 10, 24)).map((p) => p.label), [
        'septiembre y octubre',
      ]);
    });
  });
}
