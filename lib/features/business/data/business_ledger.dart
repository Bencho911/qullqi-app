import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/async/combine.dart';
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
typedef Reopened = ({List<Invoice> invoices, Bill? bill, Undo undo});

/// Lo que pasa cuando entra o sale plata del negocio: la factura o el pago
/// pendiente queda pagado, se anota el movimiento y cambia el saldo.
///
/// Cada operación queda completa o no queda, y se puede repetir sin miedo: ni
/// un doble toque ni un reintento cuentan la plata dos veces.
abstract interface class BusinessLedger {
  /// El cliente pagó: la plata entró a [accountId].
  Future<void> collect(String invoiceId, {required String accountId});

  /// Deshace [collect]: quita el ingreso y la factura vuelve a deberse.
  Future<void> undoCollect(String invoiceId);

  /// El depósito de [s] pagó su factura. La plata ya estaba en los
  /// movimientos: no se crea otro ingreso.
  Future<void> confirm(ReconcileSuggestion s);

  /// Deshace [confirm]: el depósito queda como estaba. Si mientras tanto se le
  /// escribió una nota, esa se queda.
  Future<void> undoConfirm(ReconcileSuggestion s);

  /// Le pagaste al proveedor desde [accountId].
  Future<void> pay(String billId, {required String accountId});

  /// Deshace [pay]: quita el gasto y el pago vuelve a quedar pendiente.
  Future<void> undoPay(String billId);

  /// Quita [b] de lo que se debe. Si ya se pagó, su movimiento se queda.
  /// Devuelve cómo estaba, para poder devolverlo igual.
  Future<Bill> removeBill(Bill b);

  /// Deshace [removeBill].
  Future<void> restoreBill(Bill b);

  /// Borra [tx]. Lo que se pagó con él vuelve a deberse: si no, borrar un pago
  /// que se marcó por error borraría también la deuda.
  Future<Reopened> removeMovement(Transaction tx);

  /// Borra muchos de una sola vez (lo que trajo un extracto) y devuelve las
  /// facturas que vuelven a deberse, para poder decirlo: las que se confirmaron
  /// con uno de esos depósitos. Si no, quedarían pagadas con una plata que ya
  /// no está.
  Future<List<Invoice>> removeMovements(Iterable<String> ids);

  /// Guarda en [tx] la nota que escribió la persona, sin soltar las facturas
  /// que pagó. Sin saber cuáles son no se guarda nada.
  Future<void> writeNote(Transaction tx, String written);

  /// [before] no era el pago de un cliente sino un traslado: queda como
  /// [after], y las facturas que pagó vuelven a deberse. Si no, seguirían
  /// pagadas con una plata que ya no cuenta como ingreso.
  Future<Reopened> becameTransfer(Transaction before, Transaction after);

  /// La factura [shown] se dio por pagada y no lo estaba. Sale el ingreso que
  /// se anotó; un depósito que ya estaba se queda, y solo deja de pagarla.
  Future<Reopened> stillOwed(Invoice shown);

  /// La compra [shown] se dio por pagada y no lo estaba.
  Future<Reopened> stillOwedTo(Bill shown);
}

/// Sin servidor son varios pasos: antes de actuar mira cómo está todo, y si uno
/// falla deshace los otros. El movimiento lleva un id que sale del documento, y
/// un depósito nombra en su nota la factura que pagó.
///
/// Va en la fila del [LocalLedger]: mientras se confirma que un depósito pagó
/// una factura, nadie más cambia ese depósito ni esa factura.
class LocalBusinessLedger implements BusinessLedger {
  LocalBusinessLedger({
    required this.invoices,
    required this.bills,
    required this.ledger,
    required this.now,
    this.seenInvoices,
    this.seenBills,
  });

  final LocalInvoices invoices;
  final LocalBills bills;
  final LocalLedger ledger;
  final DateTime Function() now;
  final Seen<Invoice>? seenInvoices;
  final Seen<Bill>? seenBills;

  /// [steps], de un solo paso. Un doble toque es un solo pedido.
  Future<T> _run<T>(
    String document,
    String action,
    Future<T> Function(LedgerSteps now) steps,
  ) => ledger.inOneStep(steps, request: (document, action));

  @override
  Future<void> collect(String invoiceId, {required String accountId}) =>
      _run('factura:$invoiceId', 'cobrar en $accountId', (step) async {
        final i = await _invoice(step, invoiceId);
        final payment = invoicePaymentId(i.id);
        // Pagada con un depósito que ya estaba: no entró plata otra vez.
        if (i.paidOn != null && await step.find(payment) == null) {
          throw StateError('Esa factura ya se pagó de otra forma');
        }
        await step.post(
          Transaction(
            id: payment,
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
        );
        await _orUndo(() => _markPaid(i.id), undo: () => step.remove(payment));
      });

  @override
  Future<void> undoCollect(String invoiceId) =>
      _run('factura:$invoiceId', 'deshacer cobro', (step) async {
        final gone = await step.remove(invoicePaymentId(invoiceId));
        if (gone == null) throw StateError('Ese cobro ya no está');
        await _orUndo(
          () => _reopenInvoice(invoiceId),
          undo: () => step.restore(gone),
        );
      });

  @override
  Future<void> confirm(ReconcileSuggestion s) =>
      _run('factura:${s.invoice.id}', 'confirmar', (step) async {
        final all = await _invoices(step);
        final i = all.firstWhere((i) => i.id == s.invoice.id);
        final deposit = await step.find(s.deposit.id);
        if (deposit == null || !deposit.isIncome) {
          throw StateError('Ese depósito ya no cuenta como ingreso');
        }
        // Mientras se guardaba la primera de dos facturas iguales, el depósito
        // todavía parecía libre y se ofrecía para la otra.
        if (invoicesPaidBy(
          deposit,
          all,
        ).any((o) => o.id != i.id && o.paidOn != null)) {
          throw StateError('Ese depósito ya pagó otra factura');
        }
        if (i.paidOn != null && invoicesPaidBy(deposit, [i]).isEmpty) {
          throw StateError('Esa factura ya se pagó de otra forma');
        }
        await _markPaid(i.id, on: deposit.date);
        await _orUndo(
          () => step.edit(
            deposit.id,
            (t) => t.copyWith(note: withPaymentNote(t.note, i)),
          ),
          undo: () async =>
              i.paidOn == null ? await _reopenInvoice(i.id) : null,
        );
      });

  @override
  Future<void> undoConfirm(ReconcileSuggestion s) =>
      _run('factura:${s.invoice.id}', 'deshacer confirmación', (step) async {
        final deposit = await step.find(s.deposit.id);
        if (deposit == null || invoicesPaidBy(deposit, [s.invoice]).isEmpty) {
          throw StateError('Ese depósito ya no la paga');
        }
        final before = s.deposit.note ?? '';
        // Si se le escribió una nota, solo pierde la frase de la factura.
        final free = deposit.copyWith(
          note: deposit.note == withPaymentNote(before, s.invoice)
              ? before
              : withoutPaymentNote(deposit.note ?? '', s.invoice),
        );
        await step.change(deposit, free);
        await _orUndo(
          () => _reopenInvoice(s.invoice.id),
          undo: () => step.change(free, deposit),
        );
      });

  @override
  Future<void> pay(String billId, {required String accountId}) =>
      _run('proveedor:$billId', 'pagar desde $accountId', (step) async {
        final b = await _bill(step, billId);
        final payment = billPaymentId(b.id);
        if (b.paidOn != null && await step.find(payment) == null) {
          throw StateError('Ese pago ya se registró de otra forma');
        }
        await step.post(
          Transaction(
            id: payment,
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
        );
        await _orUndo(
          () => _markBillPaid(b.id),
          undo: () => step.remove(payment),
        );
      });

  @override
  Future<void> undoPay(String billId) => _run(
    'proveedor:$billId',
    'deshacer pago',
    (step) async {
      final gone = await step.remove(billPaymentId(billId));
      if (gone == null) throw StateError('Ese pago ya no está');
      await _orUndo(() => _reopenBill(billId), undo: () => step.restore(gone));
    },
  );

  @override
  Future<Bill> removeBill(Bill b) =>
      _run('proveedor:${b.id}', 'eliminar', (step) async {
        final gone = await _bill(step, b.id);
        await bills.delete(b.id);
        return gone;
      });

  @override
  Future<void> restoreBill(Bill b) =>
      _run('proveedor:${b.id}', 'devolver', (_) => bills.restore(b));

  @override
  Future<Reopened> removeMovement(Transaction tx) =>
      _run('movimiento:${tx.id}', 'eliminar', (step) async {
        final t = await step.find(tx.id);
        // Ya se había borrado, y con él se soltó lo que pagaba.
        if (t == null) return _already;
        final billId = paidBillId(t);
        final bill = billId == null
            ? null
            : (await _bills(step))
                  .where((b) => b.paidOn != null && b.id == billId)
                  .firstOrNull;
        return await _reopen(
          step,
          t.isIncome ? invoicesPaidBy(t, await _paidInvoices(step)) : const [],
          bill,
          release: (step) => step.remove(t.id),
          hold: (step) => step.restore(t),
        );
      });

  @override
  Future<List<Invoice>> removeMovements(Iterable<String> ids) {
    final wanted = ids.toSet();
    // Dos listas distintas no son el mismo pedido: la segunda espera.
    final request = 'eliminar ${Object.hashAllUnordered(wanted)}';
    return _run('movimientos', request, (step) async {
      final paid = await _paidInvoices(step);
      final collected = {
        for (final t in await step.all())
          if (wanted.contains(t.id)) ...invoicesPaidBy(t, paid),
      }.toList();
      await _orUndo(
        () async {
          // Las facturas primero: los movimientos ya se borran todos o ninguno.
          for (final i in collected) {
            await _reopenInvoice(i.id);
          }
          await step.removeAll(wanted);
        },
        undo: () async {
          for (final i in collected) {
            await _markPaid(i.id, on: i.paidOn);
          }
        },
      );
      return collected;
    });
  }

  @override
  Future<void> writeNote(Transaction tx, String written) =>
      ledger.inOneStep((step) async {
        final t = await step.find(tx.id);
        final note = t?.note ?? '';
        final paid = t == null || !t.isIncome || note.isEmpty
            ? const <Invoice>[]
            : invoicesNotedIn(t, await _paidInvoices(step));
        await step.edit(
          tx.id,
          (t) => t.copyWith(
            note: noteKeeping(written, note: note, paid: paid),
          ),
        );
      });

  @override
  Future<Reopened> becameTransfer(Transaction before, Transaction after) =>
      ledger.inOneStep((step) async {
        final t = await step.find(before.id);
        if (t == null) throw StateError('Ese movimiento ya no está');
        final paid = invoicesPaidBy(t, await _paidInvoices(step));
        final own = LedgerSteps.merged(t, before, after);
        // Sin nombrar las facturas que pagó.
        final transfer = own.copyWith(
          note: paid.fold<String>(own.note ?? '', withoutPaymentNote),
        );
        return await _reopen(
          step,
          paid,
          null,
          release: (step) => step.change(t, transfer),
          hold: (step) => step.change(transfer, t),
        );
      });

  @override
  Future<Reopened> stillOwed(Invoice shown) =>
      _run('factura:${shown.id}', 'todavía sin pagar', (step) async {
        final i = await _invoice(step, shown.id);
        if (i.paidOn == null) return _already;
        final payments = [
          for (final t in await step.all())
            if (invoicesPaidBy(t, [i]).isNotEmpty) t,
        ];
        bool noted(Transaction t) => t.id == invoicePaymentId(i.id);
        // A un depósito del banco solo se le quita la nota que la nombra.
        Transaction free(Transaction t) =>
            t.copyWith(note: withoutPaymentNote(t.note ?? '', i));
        return await _reopen(
          step,
          [i],
          null,
          release: (step) async {
            for (final t in payments) {
              await (noted(t) ? step.remove(t.id) : step.change(t, free(t)));
            }
          },
          hold: (step) async {
            for (final t in payments) {
              await (noted(t) ? step.restore(t) : step.change(free(t), t));
            }
          },
        );
      });

  @override
  Future<Reopened> stillOwedTo(Bill shown) =>
      _run('proveedor:${shown.id}', 'todavía sin pagar', (step) async {
        final b = await _bill(step, shown.id);
        if (b.paidOn == null) return _already;
        final payment = await step.find(billPaymentId(b.id));
        return await _reopen(
          step,
          const [],
          b,
          release: (step) => step.remove(billPaymentId(b.id)),
          hold: (step) async =>
              payment == null ? null : await step.restore(payment),
        );
      });

  /// Ya estaba así, por algo que iba en camino: no hay nada que deshacer.
  static final Reopened _already = (
    invoices: const [],
    bill: null,
    undo: () => Future.error(StateError('Ya estaba así')),
  );

  /// Suelta la plata con [release] y deja pendiente lo que se pagó con ella.
  /// [hold] y las mismas fechas dejan todo como estaba. Lo uno y lo otro queda
  /// completo o no queda.
  Future<Reopened> _reopen(
    LedgerSteps step,
    List<Invoice> collected,
    Bill? bill, {
    required Future<void> Function(LedgerSteps step) release,
    required Future<void> Function(LedgerSteps step) hold,
  }) async {
    Future<void> open(LedgerSteps step) async {
      await release(step);
      for (final i in collected) {
        await _reopenInvoice(i.id);
      }
      if (bill != null) await _reopenBill(bill.id);
    }

    Future<void> close(LedgerSteps step) async {
      await hold(step);
      for (final i in collected) {
        await _markPaid(i.id, on: i.paidOn);
      }
      if (bill != null) await _markBillPaid(bill.id, on: bill.paidOn);
    }

    await _orUndo(() => open(step), undo: () => close(step));
    return (
      invoices: collected,
      bill: bill,
      undo: () => ledger.inOneStep((step) async {
        // Mientras tanto se pudo pagar de otra forma: no se paga dos veces.
        final paid = {for (final i in await _paidInvoices(step)) i.id};
        if (collected.any((i) => paid.contains(i.id)) ||
            bill != null &&
                (await _bills(step))
                    .any((b) => b.id == bill.id && b.paidOn != null)) {
          throw StateError('Ya se pagó de otra forma');
        }
        await _orUndo(() => close(step), undo: () => open(step));
      }),
    );
  }

  /// Queda [steps] completo o no queda nada: si falla, [undo] deshace lo que
  /// alcanzó a pasar.
  Future<void> _orUndo(
    Future<void> Function() steps, {
    required Future<void> Function() undo,
  }) async {
    try {
      await steps();
    } on Object {
      await undo();
      rethrow;
    }
  }

  Future<List<Invoice>> _invoices(LedgerSteps step) async =>
      (step.upToDate ? seenInvoices?.call() : null) ??
      await currentOf<List<Invoice>>(invoices.watch());

  Future<List<Bill>> _bills(LedgerSteps step) async =>
      (step.upToDate ? seenBills?.call() : null) ??
      await currentOf<List<Bill>>(bills.watch());

  Future<Iterable<Invoice>> _paidInvoices(LedgerSteps step) async =>
      (await _invoices(step)).where((i) => i.paidOn != null);

  Future<Invoice> _invoice(LedgerSteps step, String id) async =>
      (await _invoices(step)).firstWhere((i) => i.id == id);

  Future<Bill> _bill(LedgerSteps step, String id) async =>
      (await _bills(step)).firstWhere((b) => b.id == id);

  // Cada uno mira si quedó antes de darlo por perdido.

  Future<void> _markPaid(String id, {DateTime? on}) => askOnce(
    () => invoices.markPaid(id, on: on),
    done: () => _nowPaid(id, paid: true),
  );

  Future<void> _reopenInvoice(String id) =>
      askOnce(() => invoices.reopen(id), done: () => _nowPaid(id, paid: false));

  Future<bool> _nowPaid(String id, {required bool paid}) async =>
      (await currentOf(invoices.watch()))
          .any((i) => i.id == id && (i.paidOn != null) == paid);

  Future<void> _markBillPaid(String id, {DateTime? on}) => askOnce(
    () => bills.markPaid(id, on: on),
    done: () => _billNowPaid(id, paid: true),
  );

  Future<void> _reopenBill(String id) => askOnce(
    () => bills.reopen(id),
    done: () => _billNowPaid(id, paid: false),
  );

  Future<bool> _billNowPaid(String id, {required bool paid}) async =>
      (await currentOf(bills.watch()))
          .any((b) => b.id == id && (b.paidOn != null) == paid);
}

final businessLedgerProvider = Provider<BusinessLedger>(
  (ref) => LocalBusinessLedger(
    invoices: ref.watch(invoicesRepositoryProvider) as LocalInvoices,
    bills: ref.watch(billsRepositoryProvider) as LocalBills,
    ledger: ref.watch(localLedgerProvider),
    now: ref.watch(clockProvider),
    seenInvoices: () => ref.read(invoicesProvider).upToDate,
    seenBills: () => ref.read(billsProvider).upToDate,
  ),
);
