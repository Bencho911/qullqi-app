import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/storage/stored_set.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/commitments/domain/open_commitments.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/category_suggestion.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Pagos que la persona dio por hechos sin anotar el gasto, porque su banco ya
/// lo trajo con otro nombre. Cada uno es de un mes (ver [settledKey]).
final settledPaymentsProvider =
    NotifierProvider<SettledPaymentsNotifier, Set<String>>(
      SettledPaymentsNotifier.new,
    );

class SettledPaymentsNotifier extends StoredSet {
  // Olvidar uno lo dejaría otra vez vencido: alcanzan para muchos años.
  SettledPaymentsNotifier() : super('settled_payments', keep: 1000);
}

/// Lo que hay por pagar, sin las tarjetas (ver [openCommitments]).
final openCommitmentsProvider = Provider<AsyncValue<List<Commitment>>>((ref) {
  final fixed = ref.watch(commitmentsProvider);
  final transactions = ref.watch(transactionsProvider);
  final invoices = ref.watch(invoicesProvider);
  final bills = ref.watch(billsProvider);
  final settled = ref.watch(settledPaymentsProvider);
  final now = ref.watch(nowProvider);
  return combineAsync(
    [fixed, transactions, invoices, bills],
    () => openCommitments(
      fixed: fixed.requireValue,
      transactions: transactions.requireValue,
      invoices: invoices.requireValue,
      bills: bills.requireValue,
      settled: settled,
      now: now,
    ),
  );
});

/// Si el IVA de un bimestre ya se pagó.
final ivaPaidProvider = Provider<bool Function(IvaPeriod period)>((ref) {
  final transactions = ref.watch(transactionsProvider).value ?? const [];
  final settled = ref.watch(settledPaymentsProvider);
  return (p) => ivaPaid(p, transactions: transactions, settled: settled);
});

/// "Ya lo pagué", para los pagos fijos y el IVA.
class CommitmentPayments {
  CommitmentPayments({
    required this.ledger,
    required this.settled,
    required this.history,
  });

  final Ledger ledger;
  final SettledPaymentsNotifier settled;

  /// Los movimientos que ya hay: de ahí sale la categoría.
  final List<Transaction> Function() history;

  /// La plata salió de [from]. Sin cuenta, el gasto ya está en los
  /// movimientos: solo se cierra el mes.
  Future<void> pay(Commitment c, {Account? from}) async {
    if (from == null) {
      await close([c]);
      return;
    }
    await ledger.post(
      Transaction(
        id: paymentMovementId(c),
        title: c.title,
        amount: c.amount,
        kind: TransactionKind.expense,
        accountId: from.id,
        categoryId:
            suggestCategory(
              c.title,
              kind: TransactionKind.expense,
              rules: const [],
              history: history(),
            )?.categoryId ??
            Categories.other.id,
        ownership: c.ownership,
        date: ledger.now(),
        source: TransactionSource.manual,
      ),
    );
  }

  /// Da por pagados esos meses sin anotar ningún gasto.
  Future<void> close(List<Commitment> cycles) =>
      settled.addAll([for (final c in cycles) settledKey(c, ledger.now())]);

  /// Deshace [close].
  Future<void> reopen(List<Commitment> cycles) =>
      settled.removeWhere((key) => cycles.any((c) => settles(key, c)));

  /// Deshace [pay]: el pago vuelve a quedar pendiente.
  Future<void> undo(Commitment c) async {
    await reopen([c]);
    final movement = history()
        .where((t) => t.id == paymentMovementId(c))
        .firstOrNull;
    if (movement != null) await ledger.remove(movement);
  }
}

final commitmentPaymentsProvider = Provider<CommitmentPayments>(
  (ref) => CommitmentPayments(
    ledger: ref.watch(ledgerProvider),
    settled: ref.watch(settledPaymentsProvider.notifier),
    history: () => ref.read(transactionsProvider).value ?? const [],
  ),
);
