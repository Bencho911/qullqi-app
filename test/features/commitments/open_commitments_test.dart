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

DateTime _due(List<Transaction> txs, {Set<String> settled = const {}}) =>
    currentCycle(_rent, transactions: txs, settled: settled).due;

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
    }) => openCommitments(
      fixed: const [],
      transactions: txs,
      invoices: [invoice],
      bills: const [],
      settled: settled,
      now: now,
    );

    for (final day in [
      DateTime(2026, 10, 31),
      DateTime(2026, 11),
      DateTime(2026, 11, 12),
      DateTime(2026, 11, 13),
      DateTime(2026, 11, 30),
    ]) {
      test('el ${day.day}/${day.month} se sigue restando', () {
        final open = on(day);
        expect(open.single.id, 'iva:2026-9');
        expect(open.single.amount, 190000);
        expect(open.single.due, DateTime(2026, 11, 12));
      });
    }

    test('pasado el mes en que se paga, ya no', () {
      expect(on(DateTime(2026, 12)), isEmpty);
    });

    test('"Ya lo pagué" lo cierra, con el gasto anotado o sin él', () {
      final now = DateTime(2026, 11, 5);
      final c = on(now).single;
      expect(on(now, settled: {paymentCycle(c.id, c.due)}), isEmpty);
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
