import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/data/one_step.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Lo que pasa cuando entra o sale plata del negocio: la factura o el pago
/// pendiente queda pagado, se anota el movimiento y cambia el saldo.
///
/// Para la pantalla es un solo paso y se puede repetir sin miedo: antes de
/// actuar mira cómo está todo, y el movimiento lleva un id que sale del
/// documento. Ni un doble toque ni un reintento lo cuentan dos veces.
class BusinessLedger {
  BusinessLedger({
    required this.invoices,
    required this.bills,
    required this.ledger,
    required this.now,
  });

  final InvoicesRepository invoices;
  final BillsRepository bills;
  final Ledger ledger;
  final DateTime Function() now;
  final _once = OneAtATime();

  static String _incomeId(String invoiceId) => 'pago-factura-$invoiceId';
  static String _expenseId(String billId) => 'pago-proveedor-$billId';

  /// El cliente pagó: la plata entró a [accountId].
  Future<void> collect(String invoiceId, {required String accountId}) =>
      _once.run('factura:$invoiceId', 'cobrar', () async {
        final i = (await currentOf(invoices.watch()))
            .where((i) => i.id == invoiceId)
            .firstOrNull;
        if (i == null || i.paidOn != null) return;
        await _settle(
          Transaction(
            id: _incomeId(i.id),
            title: 'Pago ${i.client}',
            amount: i.total,
            kind: TransactionKind.income,
            accountId: accountId,
            categoryId: Categories.fees.id,
            ownership: Ownership.business,
            date: now(),
            note: paymentNote(i),
            source: TransactionSource.manual,
          ),
          close: () => invoices.markPaid(i.id),
        );
      });

  /// Deshace [collect]: quita el ingreso y la factura vuelve a deberse.
  Future<void> undoCollect(String invoiceId) =>
      _once.run('factura:$invoiceId', 'deshacer cobro', () async {
        await _forget(_incomeId(invoiceId));
        await invoices.reopen(invoiceId);
      });

  /// El depósito de [s] pagó su factura. La plata ya estaba en los
  /// movimientos: no se crea otro ingreso.
  Future<void> confirm(ReconcileSuggestion s) =>
      _once.run('factura:${s.invoice.id}', 'confirmar', () async {
        final note = paymentNote(s.invoice);
        await invoices.markPaid(s.invoice.id, on: s.deposit.date);
        try {
          await ledger.transactions.update(
            s.deposit.copyWith(
              note: s.deposit.note == null ? note : '${s.deposit.note}. $note',
            ),
          );
        } on Object {
          await invoices.reopen(s.invoice.id);
          rethrow;
        }
      });

  /// Deshace [confirm]: el depósito queda como estaba.
  Future<void> undoConfirm(ReconcileSuggestion s) =>
      _once.run('factura:${s.invoice.id}', 'deshacer confirmación', () async {
        await ledger.transactions.update(s.deposit);
        await invoices.reopen(s.invoice.id);
      });

  /// Le pagaste al proveedor desde [accountId].
  Future<void> pay(String billId, {required String accountId}) =>
      _once.run('proveedor:$billId', 'pagar', () async {
        final b = (await currentOf(bills.watch()))
            .where((b) => b.id == billId)
            .firstOrNull;
        if (b == null || b.paidOn != null) return;
        await _settle(
          Transaction(
            id: _expenseId(b.id),
            title: b.supplier,
            amount: b.amount,
            kind: TransactionKind.expense,
            accountId: accountId,
            categoryId: b.categoryId,
            ownership: Ownership.business,
            date: now(),
            note: b.concept,
            source: TransactionSource.manual,
          ),
          close: () => bills.markPaid(b.id),
        );
      });

  /// Deshace [pay]: quita el gasto y el pago vuelve a quedar pendiente.
  Future<void> undoPay(String billId) =>
      _once.run('proveedor:$billId', 'deshacer pago', () async {
        await _forget(_expenseId(billId));
        await bills.reopen(billId);
      });

  /// Anota [tx], mueve el saldo y cierra el documento. Si algo falla, deshace
  /// lo anterior: o queda todo, o no queda nada.
  Future<void> _settle(
    Transaction tx, {
    required Future<void> Function() close,
  }) async {
    // Pudo quedar de un intento que se cortó a la mitad.
    await _forget(tx.id);
    await ledger.transactions.add(tx);
    var moved = false;
    try {
      await ledger.accounts.applyDelta(tx.accountId, tx.signedAmount);
      moved = true;
      await close();
    } on Object {
      await (moved ? ledger.remove(tx) : ledger.transactions.delete(tx.id));
      rethrow;
    }
  }

  Future<void> _forget(String movementId) async {
    final tx = (await currentOf(ledger.transactions.watch()))
        .where((t) => t.id == movementId)
        .firstOrNull;
    if (tx != null) await ledger.remove(tx);
  }
}

final businessLedgerProvider = Provider<BusinessLedger>(
  (ref) => BusinessLedger(
    invoices: ref.watch(invoicesRepositoryProvider),
    bills: ref.watch(billsRepositoryProvider),
    ledger: ref.watch(ledgerProvider),
    now: ref.watch(clockProvider),
  ),
);
