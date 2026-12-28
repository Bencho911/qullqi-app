import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Lo que vuelve a deberse, y cómo dejarlo pagado otra vez.
typedef Reopened = ({
  List<Invoice> invoices,
  Bill? bill,
  Future<void> Function() undo,
});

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

  /// El cliente pagó: la plata entró a [accountId].
  Future<void> collect(String invoiceId, {required String accountId}) =>
      _once.run('factura:$invoiceId', 'cobrar', () async {
        final i = (await currentOf(invoices.watch()))
            .where((i) => i.id == invoiceId)
            .firstOrNull;
        if (i == null || i.paidOn != null) return;
        await _settle(
          Transaction(
            id: invoicePaymentId(i.id),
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
        await _forget(invoicePaymentId(invoiceId));
        await invoices.reopen(invoiceId);
      });

  /// El depósito de [s] pagó su factura. La plata ya estaba en los
  /// movimientos: no se crea otro ingreso.
  Future<void> confirm(ReconcileSuggestion s) =>
      _once.run('factura:${s.invoice.id}', 'confirmar', () async {
        await invoices.markPaid(s.invoice.id, on: s.deposit.date);
        try {
          await ledger.change(s.deposit, _noted(s));
        } on Object {
          await invoices.reopen(s.invoice.id);
          rethrow;
        }
      });

  /// Deshace [confirm]: el depósito queda como estaba.
  Future<void> undoConfirm(ReconcileSuggestion s) =>
      _once.run('factura:${s.invoice.id}', 'deshacer confirmación', () async {
        await ledger.change(_noted(s), s.deposit);
        await invoices.reopen(s.invoice.id);
      });

  /// El depósito de [s] con la nota que nombra su factura.
  static Transaction _noted(ReconcileSuggestion s) =>
      s.deposit.copyWith(note: withPaymentNote(s.deposit.note, s.invoice));

  /// Le pagaste al proveedor desde [accountId].
  Future<void> pay(String billId, {required String accountId}) =>
      _once.run('proveedor:$billId', 'pagar', () async {
        final b = (await currentOf(bills.watch()))
            .where((b) => b.id == billId)
            .firstOrNull;
        if (b == null || b.paidOn != null) return;
        await _settle(
          Transaction(
            id: billPaymentId(b.id),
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
        await _forget(billPaymentId(billId));
        await bills.reopen(billId);
      });

  /// Borra [tx]. Lo que se pagó con él vuelve a deberse: si no, borrar un pago
  /// que se marcó por error borraría también la deuda.
  Future<Reopened> removeMovement(Transaction tx) => _once.run(
    'movimiento:${tx.id}',
    'eliminar',
    () async {
      final collected = tx.isIncome
          ? invoicesPaidBy(
              tx,
              (await currentOf(invoices.watch())).where(_isPaidInvoice),
            )
          : const <Invoice>[];
      final bill = isBillPayment(tx.id)
          ? (await currentOf(bills.watch()))
                .where((b) => b.paidOn != null && tx.id == billPaymentId(b.id))
                .firstOrNull
          : null;
      return await _reopen(
        collected,
        bill,
        release: () => ledger.remove(tx),
        hold: () => ledger.restore(tx),
      );
    },
  );

  /// Borra muchos de una sola vez (lo que trajo un extracto) y devuelve las
  /// facturas que vuelven a deberse, para poder decirlo: las que se confirmaron
  /// con uno de esos depósitos. Si no, quedarían pagadas con una plata que ya
  /// no está.
  ///
  /// Queda todo o no queda nada.
  Future<List<Invoice>> removeMovements(Iterable<String> ids) {
    final wanted = ids.toSet();
    // Dos listas distintas no son el mismo pedido: la segunda espera.
    final request = 'eliminar ${Object.hashAllUnordered(wanted)}';
    return _once.run('movimientos', request, () async {
      final paid = (await currentOf(invoices.watch()))
          .where(_isPaidInvoice)
          .toList();
      final collected = {
        for (final t in await currentOf(ledger.transactions.watch()))
          if (wanted.contains(t.id)) ...invoicesPaidBy(t, paid),
      }.toList();
      try {
        // Las facturas primero: los movimientos ya se borran todos o ninguno.
        for (final i in collected) {
          await invoices.reopen(i.id);
        }
        await ledger.removeAll(wanted);
      } on Object {
        for (final i in collected) {
          await invoices.markPaid(i.id, on: i.paidOn);
        }
        rethrow;
      }
      return collected;
    });
  }

  /// [before] no era el pago de un cliente sino un traslado: queda como
  /// [after], sin nombrar las facturas que pagó, y ellas vuelven a deberse. Si
  /// no, seguirían pagadas con una plata que ya no cuenta como ingreso.
  Future<Reopened> becameTransfer(Transaction before, Transaction after) async {
    final collected = currentOf(invoices.watch())
        .then((all) => invoicesPaidBy(before, all.where(_isPaidInvoice)));
    // Se pide sin esperar a saber cuáles son: si la persona se corrige mientras
    // llegan, eso va después y es lo que queda.
    await ledger.change(
      before,
      collected.then(
        (paid) => after.copyWith(
          note: paid.fold<String>(after.note ?? '', withoutPaymentNote),
        ),
      )..ignore(), // Si falla, falla el cambio.
    );
    return await _reopen(
      await collected,
      null,
      hold: () => ledger.change(after, before),
    );
  }

  /// La factura [i] se dio por pagada y no lo estaba. Sale el ingreso que se
  /// anotó; a un depósito del banco, que no se borra, solo se le quita la nota
  /// que la nombra.
  Future<Reopened> stillOwed(Invoice i) =>
      _once.run('factura:${i.id}', 'todavía sin pagar', () async {
        final payments = [
          for (final t in await currentOf(ledger.transactions.watch()))
            if (invoicesPaidBy(t, [i]).isNotEmpty) t,
        ];
        bool noted(Transaction t) => t.id == invoicePaymentId(i.id);
        Transaction free(Transaction t) =>
            t.copyWith(note: withoutPaymentNote(t.note ?? '', i));
        return await _reopen(
          [i],
          null,
          release: () async {
            for (final t in payments) {
              await (noted(t) ? ledger.remove(t) : ledger.change(t, free(t)));
            }
          },
          hold: () async {
            for (final t in payments) {
              await (noted(t) ? ledger.restore(t) : ledger.change(free(t), t));
            }
          },
        );
      });

  /// La compra [b] se dio por pagada y no lo estaba.
  Future<Reopened> stillOwedTo(Bill b) =>
      _once.run('proveedor:${b.id}', 'todavía sin pagar', () async {
        final payment = (await currentOf(ledger.transactions.watch()))
            .where((t) => t.id == billPaymentId(b.id))
            .firstOrNull;
        return await _reopen(
          const [],
          b,
          release: () async {
            if (payment != null) await ledger.remove(payment);
          },
          hold: () async {
            if (payment != null) await ledger.restore(payment);
          },
        );
      });

  static bool _isPaidInvoice(Invoice i) => i.paidOn != null;

  /// Suelta la plata con [release], si falta, y deja pendiente lo que se pagó
  /// con ella. Si algo falla, [hold] y las mismas fechas dejan todo como
  /// estaba.
  Future<Reopened> _reopen(
    List<Invoice> collected,
    Bill? bill, {
    required Future<void> Function() hold,
    Future<void> Function()? release,
  }) async {
    Future<void> undo() async {
      await hold();
      for (final i in collected) {
        await invoices.markPaid(i.id, on: i.paidOn);
      }
      if (bill != null) await bills.markPaid(bill.id, on: bill.paidOn);
    }

    try {
      await release?.call();
      for (final i in collected) {
        await invoices.reopen(i.id);
      }
      if (bill != null) await bills.reopen(bill.id);
    } on Object {
      await undo();
      rethrow;
    }
    return (invoices: collected, bill: bill, undo: undo);
  }

  /// Anota [tx], mueve el saldo y cierra el documento. Si algo falla, deshace
  /// lo anterior: o queda todo, o no queda nada.
  Future<void> _settle(
    Transaction tx, {
    required Future<void> Function() close,
  }) async {
    // Pudo quedar de un intento que se cortó a la mitad.
    await _forget(tx.id);
    await ledger.post(tx);
    try {
      await close();
    } on Object {
      await ledger.remove(tx);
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
