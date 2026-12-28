import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/notifications/presentation/notice_row.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

final _now = DateTime(2026, 10, 24, 14, 45);

Account _visa({int statement = 1140000, int minimum = 0, DateTime? due}) =>
    Account(
      id: 'visa',
      institution: 'Bancolombia',
      nickname: 'Visa',
      kind: AccountKind.creditCard,
      last4: '4521',
      ownership: Ownership.personal,
      balance: statement,
      statementBalance: statement,
      minimumPayment: minimum,
      paymentDue: due ?? DateTime(2026, 10, 27),
      status: ConnectionStatus.connected,
      lastSync: _now,
    );

Transaction _tx(
  String title,
  int amount, {
  TransactionKind kind = TransactionKind.expense,
}) => Transaction(
  id: title,
  title: title,
  amount: amount,
  kind: kind,
  accountId: 'nequi',
  categoryId: Categories.other.id,
  ownership: Ownership.personal,
  date: DateTime(2026, 10, 24, 9),
);

List<Notice> _notices({
  List<Account> accounts = const [],
  List<Transaction> transactions = const [],
  List<Investment> investments = const [],
  List<Anomaly> anomalies = const [],
  List<Obligation> obligations = const [],
  List<Invoice> invoices = const [],
  DateTime? now,
}) => buildNotices(
  now: now ?? _now,
  accounts: accounts,
  commitments: const [],
  transactions: transactions,
  budgets: const [],
  invoices: invoices,
  hasBusiness: true,
  enabled: NoticeKind.values.toSet(),
  investments: investments,
  anomalies: anomalies,
  obligations: obligations,
);

void main() {
  group('Una cuenta en rojo', () {
    Transaction move(
      String id,
      int day,
      int amount, {
      TransactionKind kind = TransactionKind.expense,
      TransactionSource source = TransactionSource.manual,
    }) => Transaction(
      id: id,
      title: id,
      amount: amount,
      kind: kind,
      accountId: 'efectivo',
      categoryId: Categories.other.id,
      ownership: Ownership.personal,
      date: DateTime(2026, 10, day),
      source: source,
    );

    String idAt(int balance, List<Transaction> transactions) => _notices(
      accounts: [
        Account(
          id: 'efectivo',
          institution: 'Efectivo',
          kind: AccountKind.cash,
          last4: '',
          ownership: Ownership.personal,
          balance: balance,
          status: ConnectionStatus.manual,
          lastSync: _now,
        ),
      ],
      transactions: transactions,
    ).single.id;

    test('"Ya lo sé" vale por esa vez', () {
      const comesIn = TransactionKind.income;
      final fell = [
        move('sueldo', 1, 100000, kind: comesIn),
        move('mercado', 2, 115000),
      ];
      final id = idAt(-15000, fell);
      // Gastar más, o traer un extracto, no es otra caída.
      expect(idAt(-35000, [...fell, move('taxi', 3, 20000)]), id);
      expect(
        idAt(-15000, [
          ...fell,
          move('viejo', 3, 90000, source: TransactionSource.imported),
        ]),
        id,
      );
      // Se recuperó y volvió a caer.
      expect(
        idAt(-65000, [
          ...fell,
          move('pago', 3, 50000, kind: comesIn),
          move('arriendo', 4, 100000),
        ]),
        isNot(id),
      );
    });
  });

  group('La tarjeta con el mínimo cubierto', () {
    test('deja de estar por resolver y dice qué falta para no tener '
        'intereses', () {
      final due = _notices(accounts: [_visa(minimum: 180000)]).single;
      expect(due.actionable, isTrue);
      expect(due.title, 'Paga tu tarjeta Visa ••\u00A04521');

      final covered = _notices(accounts: [_visa()]).single;
      expect(covered.actionable, isFalse);
      expect(
        covered.title,
        'Ya cubriste el mínimo de tu tarjeta Visa ••\u00A04521',
      );
      expect(
        covered.body,
        r'Si pagas $1.140.000 hasta el 27 de octubre, no te cobran intereses.',
      );
      expect(covered.route, '/cuenta/visa');
    });

    test('pasada la fecha no promete algo que ya no sirve, ni la llama '
        'vencida', () {
      final late = _visa(due: DateTime(2026, 10, 22));
      expect(_notices(accounts: [late]), isEmpty);
      final payment = upcomingPayments(
        accounts: [late],
        commitments: const [],
        scope: Scope.all,
        now: _now,
      ).single;
      expect(payment.overdueOn(_now), isFalse);
      expect(payment.dueLabel(_now), 'Era hasta el 22 de octubre');
    });

    test('sin el mínimo, vencida sigue siendo vencida', () {
      final payment = upcomingPayments(
        accounts: [_visa(minimum: 180000, due: DateTime(2026, 10, 22))],
        commitments: const [],
        scope: Scope.all,
        now: _now,
      ).single;
      expect(payment.overdueOn(_now), isTrue);
      expect(payment.dueLabel(_now), 'Venció hace 2 días');
    });
  });

  test('un saldo o un pago del año pasado dice de qué año es', () {
    Account bank(DateTime lastSync) => Account(
      id: 'davivienda',
      institution: 'Davivienda',
      kind: AccountKind.savings,
      last4: '7788',
      ownership: Ownership.personal,
      balance: 100000,
      status: ConnectionStatus.needsReconnect,
      lastSync: lastSync,
    );
    expect(
      _notices(accounts: [bank(DateTime(2025, 9, 19))]).single.body,
      'Venció el permiso: el saldo es del 19 de septiembre de 2025.',
    );
    expect(
      _notices(accounts: [bank(DateTime(2026, 9, 19))]).single.body,
      'Venció el permiso: el saldo es del 19 de septiembre.',
    );
    final iva = UpcomingPayment(
      id: 'iva:2025-9',
      title: 'IVA de septiembre y octubre',
      amount: 190000,
      due: DateTime(2025, 11, 12),
      ownership: Ownership.business,
      kind: PaymentKind.tax,
    );
    expect(iva.dueLabel(_now), 'Era hacia el 12 de noviembre de 2025');
  });

  group('Los que no se van solos se pueden cerrar', () {
    test('cobro duplicado, CDT e impuestos dicen cómo', () {
      final rappi = _tx('Rappi pedido', 32000);
      final all = _notices(
        accounts: [_visa(minimum: 180000)],
        anomalies: [
          Anomaly(kind: AnomalyKind.duplicate, transaction: rappi, twin: rappi),
        ],
        investments: [
          Investment(
            id: 'cdt',
            name: 'CDT Confiar',
            kind: InvestmentKind.cdt,
            institution: 'Confiar',
            value: 1000000,
            invested: 1000000,
            ownership: Ownership.personal,
            openedOn: DateTime(2026, 4, 30),
            maturity: DateTime(2026, 10, 30),
            status: ConnectionStatus.connected,
            lastSync: _now,
          ),
        ],
        obligations: [
          Obligation(
            kind: ObligationKind.pila,
            title: 'Seguridad social (PILA)',
            detail: 'Aportes de octubre',
            due: DateTime(2026, 10, 28),
          ),
        ],
      );
      String? closeOf(String start) =>
          all.firstWhere((n) => n.title.startsWith(start)).dismissal?.label;
      expect(closeOf('Posible cobro duplicado'), 'Fueron dos compras');
      expect(closeOf('Se acerca el vencimiento'), 'Ya lo sé');
      expect(closeOf('Seguridad social'), 'Ya lo hice');
      // Un pago se va al pagarlo: no se puede dar por visto.
      expect(closeOf('Paga tu tarjeta'), isNull);
    });
  });

  group('Ninguna frase queda con dos puntos seguidos', () {
    test('un nombre que termina en punto no agrega otro', () {
      final all = [
        ..._notices(
          transactions: [
            _tx(
              'Pago Estudio Alameda S.A.S.',
              2500000,
              kind: TransactionKind.income,
            ),
          ],
        ),
        ..._notices(
          investments: [
            Investment(
              id: 'cdt',
              name: 'CDT Finanzauto S.A.',
              kind: InvestmentKind.cdt,
              institution: 'Finanzauto S.A.',
              value: 1000000,
              invested: 1000000,
              ownership: Ownership.personal,
              openedOn: DateTime(2026, 4, 30),
              maturity: DateTime(2026, 10, 30),
              status: ConnectionStatus.needsReconnect,
              lastSync: _now,
            ),
          ],
        ),
      ];
      expect(all, hasLength(3));
      expect(all.first.body, 'Pago Estudio Alameda S.A.S. Hoy.');
      for (final n in all) {
        expect(n.title, isNot(contains('..')));
        expect(n.body, isNot(contains('..')));
        expect(noticeSpoken(n), isNot(contains('..')));
      }
    });
  });
}
