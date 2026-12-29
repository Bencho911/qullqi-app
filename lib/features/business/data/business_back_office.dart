import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/memory_list.dart';
import 'package:inti/core/storage/stored_set.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/accountant.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

// ---------------------------------------------------------------------------
// Pagos a proveedores
// ---------------------------------------------------------------------------

/// Lo que el negocio les debe a sus proveedores. Se paga y se elimina con
/// `BusinessLedger`.
abstract interface class BillsRepository {
  Stream<List<Bill>> watch();

  /// Registra una compra por pagar, hecha el día [boughtOn] (por defecto, hoy).
  /// Con [requestId], repetir la misma solicitud devuelve la que ya se creó.
  Future<Bill> create({
    required String supplier,
    required String concept,
    required int amount,
    required DateTime due,
    required String categoryId,
    DateTime? boughtOn,
    String? requestId,
  });
}

/// Lo que además necesitan las versiones locales (ver [LocalInvoices]).
abstract interface class LocalBills implements BillsRepository {
  /// Lo deja pagado (hoy, o el día [on]). Si ya lo estaba, no cambia nada.
  Future<void> markPaid(String id, {DateTime? on});

  /// Vuelve a dejarlo pendiente.
  Future<void> reopen(String id);

  Future<void> delete(String id);

  /// Devuelve un pago eliminado. Si ya está, no cambia nada.
  Future<void> restore(Bill bill);
}

final billsRepositoryProvider = Provider<BillsRepository>((ref) {
  final repo = MockBillsRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final billsProvider = StreamProvider<List<Bill>>(
  (ref) => ref.watch(billsRepositoryProvider).watch(),
);

class MockBillsRepository implements LocalBills {
  MockBillsRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _store = MemoryList(
         initial: demo ? _seed(now()) : const [],
         latency: latency,
       );

  final DateTime Function() now;
  final Duration latency;
  final MemoryList<Bill> _store;
  final _byRequest = <String, String>{};
  int _seq = 0;

  @override
  Stream<List<Bill>> watch() => _store.watch();

  @override
  Future<Bill> create({
    required String supplier,
    required String concept,
    required int amount,
    required DateTime due,
    required String categoryId,
    DateTime? boughtOn,
    String? requestId,
  }) async {
    await _store.roundTrip();
    final made = _byRequest[requestId];
    final same = _store.items.where((b) => b.id == made).firstOrNull;
    if (same != null) return same;
    final bill = Bill(
      id: 'b-new-${_seq++}',
      supplier: supplier.trim(),
      concept: concept.trim(),
      amount: amount,
      due: dateOnly(due),
      categoryId: categoryId,
      boughtOn: dateOnly(boughtOn ?? now()),
    );
    if (requestId != null) _byRequest[requestId] = bill.id;
    _store.prepend(bill);
    return bill;
  }

  @override
  Future<void> markPaid(String id, {DateTime? on}) async {
    await _store.roundTrip();
    final t = on ?? now();
    _store.update((b) => b.id == id && b.paidOn == null, (b) => b.paid(t));
  }

  @override
  Future<void> reopen(String id) async {
    await _store.roundTrip();
    _store.update((b) => b.id == id, (b) => b.reopened());
  }

  @override
  Future<void> delete(String id) async {
    await _store.roundTrip();
    _store.removeWhere((b) => b.id == id);
  }

  @override
  Future<void> restore(Bill bill) async {
    await _store.roundTrip();
    if (_store.items.any((b) => b.id == bill.id)) return;
    _store.prepend(bill);
  }

  void dispose() => _store.dispose();

  static List<Bill> _seed(DateTime now) {
    final today = dateOnly(now);
    DateTime d(int days) => today.add(Duration(days: days));
    return [
      Bill(
        id: 'b-2',
        supplier: 'Papelería El Norte',
        concept: 'Insumos de oficina',
        amount: 180000,
        due: d(-3),
        categoryId: Categories.other.id,
        boughtOn: d(-18),
      ),
      Bill(
        id: 'b-1',
        supplier: 'Diseño Gráfico Andino',
        concept: 'Diseño de empaques',
        amount: 450000,
        due: d(12),
        categoryId: Categories.other.id,
        boughtOn: d(-3),
      ),
      Bill(
        id: 'b-0',
        supplier: 'Hosting Colombia',
        concept: 'Plan anual',
        amount: 320000,
        due: d(-40),
        categoryId: Categories.software.id,
        boughtOn: d(-55),
        paidOn: d(-41),
      ),
    ];
  }
}

// ---------------------------------------------------------------------------
// Acceso del contador
// ---------------------------------------------------------------------------

abstract interface class AccountantRepository {
  Stream<List<AccountantInvite>> watch();

  /// Invita a [email] a ver el negocio. Si ya tiene acceso o una invitación
  /// pendiente, devuelve esa.
  Future<AccountantInvite> invite(String email);
  Future<void> revoke(String id);
}

final accountantRepositoryProvider = Provider<AccountantRepository>((ref) {
  final repo = MockAccountantRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final accountantInvitesProvider = StreamProvider<List<AccountantInvite>>(
  (ref) => ref.watch(accountantRepositoryProvider).watch(),
);

class MockAccountantRepository implements AccountantRepository {
  MockAccountantRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _store = MemoryList(
         initial: demo ? _seed(now()) : const [],
         latency: latency,
       );

  final DateTime Function() now;
  final Duration latency;
  final MemoryList<AccountantInvite> _store;
  int _seq = 0;

  @override
  Stream<List<AccountantInvite>> watch() => _store.watch();

  @override
  Future<AccountantInvite> invite(String email) async {
    await _store.roundTrip();
    final address = email.trim().toLowerCase();
    final same = _store.items
        .where((i) => i.email == address && i.status != InviteStatus.revoked)
        .firstOrNull;
    if (same != null) return same;
    final invite = AccountantInvite(
      id: 'inv-${_seq++}',
      email: address,
      createdAt: dateOnly(now()),
      status: InviteStatus.pending,
    );
    _store.prepend(invite);
    return invite;
  }

  @override
  Future<void> revoke(String id) async {
    await _store.roundTrip();
    _store.update(
      (i) => i.id == id,
      (i) => i.copyWith(status: InviteStatus.revoked),
    );
  }

  void dispose() => _store.dispose();

  static List<AccountantInvite> _seed(DateTime now) => [
    AccountantInvite(
      id: 'inv-seed',
      email: 'contadora@estudiocontable.co',
      createdAt: dateOnly(now).subtract(const Duration(days: 60)),
      status: InviteStatus.active,
    ),
  ];
}

/// El archivo para el contador. No existe hasta tener todas las fuentes: a
/// medias, le llegarían cuentas incompletas sin que nadie lo note.
final ProviderFamily<AsyncValue<AccountantExport>, ExportPeriod>
accountantExportProvider =
    Provider.family<AsyncValue<AccountantExport>, ExportPeriod>((ref, period) {
      final invoices = ref.watch(invoicesProvider);
      final bills = ref.watch(billsProvider);
      final txs = ref.watch(transactionsProvider);
      final now = ref.watch(nowProvider);
      return combineAsync(
        [invoices, bills, txs],
        () => buildAccountantExport(
          invoices: invoices.requireValue,
          bills: bills.requireValue,
          transactions: txs.requireValue,
          period: period,
          now: now,
        ),
      );
    });

// ---------------------------------------------------------------------------
// Pagos por confirmar
// ---------------------------------------------------------------------------

/// Sugerencias que la persona descartó ("No es este pago").
final dismissedReconcileProvider =
    NotifierProvider<DismissedReconcileNotifier, Set<String>>(
      DismissedReconcileNotifier.new,
    );

class DismissedReconcileNotifier extends StoredSet {
  DismissedReconcileNotifier() : super('reconcile_dismissed', keep: 300);
}

/// Depósitos que parecen pagar una factura abierta.
final reconcileSuggestionsProvider =
    Provider<AsyncValue<List<ReconcileSuggestion>>>((ref) {
      final invoices = ref.watch(invoicesProvider);
      final txs = ref.watch(transactionsProvider);
      final dismissed = ref.watch(dismissedReconcileProvider);
      final now = ref.watch(nowProvider);
      return combineAsync(
        [invoices, txs],
        () => suggestMatches(
          invoices: invoices.requireValue,
          transactions: txs.requireValue,
          now: now,
          dismissed: dismissed,
        ),
      );
    });
