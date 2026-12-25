import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/domain/money_summary.dart';

final _now = DateTime(2026, 10, 24, 14, 45);

UpcomingPayment _pay(int inDays, int amount) => UpcomingPayment(
  id: 'p$inDays-$amount',
  title: 'Pago',
  amount: amount,
  due: DateTime(2026, 10, 24 + inDays),
  ownership: Ownership.personal,
  kind: PaymentKind.bill,
);

MoneySummary _summary(int liquid, List<UpcomingPayment> payments) =>
    MoneySummary(
      liquid: liquid,
      committed: payments
          .where((p) => p.due.difference(_now).inDays <= 30)
          .fold(0, (s, p) => s + p.amount),
      netWorth: liquid,
      payments: payments,
    );

void main() {
  test('termina siempre en el disponible', () {
    final s = _summary(1000, [_pay(2, 300), _pay(9, 200)]);
    final h = Horizon.of(s, _now);
    expect(h.start, 1000);
    expect(h.end, s.available);
    expect(h.end, 500);
  });

  test('cada pago baja un escalón en su fecha', () {
    final h = Horizon.of(_summary(1000, [_pay(2, 300), _pay(9, 200)]), _now);
    expect(h.leftOn(0), 1000);
    expect(h.leftOn(1), 1000);
    expect(h.leftOn(2), 700);
    expect(h.leftOn(8), 700);
    expect(h.leftOn(30), 500);
    expect(h.lastOn(1), isNull);
    expect(h.lastOn(5)!.payment.amount, 300);
  });

  test('lo vencido se cuenta desde hoy', () {
    final h = Horizon.of(_summary(1000, [_pay(-3, 100)]), _now);
    expect(h.steps.single.day, 0);
    expect(h.steps.single.overdue(_now), isTrue);
    expect(h.leftOn(0), 900);
  });

  test('un pago más allá de 30 días no entra', () {
    final h = Horizon.of(_summary(1000, [_pay(5, 100), _pay(45, 800)]), _now);
    expect(h.steps, hasLength(1));
    expect(h.end, 900);
  });

  test('puede quedar por debajo de cero', () {
    final h = Horizon.of(_summary(500, [_pay(3, 700)]), _now);
    expect(h.end, -200);
  });

  test('sin pagos, todo lo que hay está disponible', () {
    final h = Horizon.of(_summary(800, const []), _now);
    expect(h.end, 800);
    expect(h.leftOn(12), 800);
  });
}
