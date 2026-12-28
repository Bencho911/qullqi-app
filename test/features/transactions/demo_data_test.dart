import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/domain/open_commitments.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// La demostración se abre cualquier día y a cualquier hora.
void main() {
  Future<void> on(DateTime now) async {
    final txs = await MockTransactionsRepository(
      now: () => now,
      latency: Duration.zero,
    ).watch().first;
    final ahead = txs.where((t) => t.date.isAfter(now)).map((t) => t.title);
    expect(ahead, isEmpty, reason: 'todavía no ha pasado, el $now');

    final fixed = await MockCommitmentsRepository(
      now: () => now,
      latency: Duration.zero,
    ).watch().first;
    final open = openCommitments(
      fixed: fixed,
      transactions: txs,
      invoices: const [],
      bills: const [],
      settled: const {},
      now: now,
    );
    for (final c in fixed) {
      expect(
        open.any((o) => o.id == c.id && o.due == c.due),
        isTrue,
        reason: '${c.title} parece pagado el $now',
      );
    }
  }

  test('nada de lo que muestra está en el futuro', () async {
    for (var hour = 0; hour < 24; hour++) {
      await on(DateTime(2026, 10, 24, hour, 10));
    }
  });

  test('lo que vence no parece pagado, ningún día del año', () async {
    for (var d = 0; d < 366; d++) {
      final day = dayAfter(DateTime(2026, 12, 20), d);
      await on(DateTime(day.year, day.month, day.day, 10, 30));
    }
  });
}
