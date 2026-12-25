import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show NotifierProviderFamily, ProviderFamily;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/period_flow.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// Filtros activos de la pestaña Movimientos (se conservan al cambiar de
/// pestaña y volver).
final transactionFilterProvider =
    NotifierProvider<TransactionFilterNotifier, TransactionFilter>(
      TransactionFilterNotifier.new,
    );

class TransactionFilterNotifier extends Notifier<TransactionFilter> {
  @override
  TransactionFilter build() {
    // En otra vista son otras cuentas: ese filtro se suelta. El mes y lo demás
    // siguen, para comparar lo personal con el negocio.
    ref.listen(
      scopeProvider,
      (_, _) => state = state.copyWith(accountIds: const {}),
    );
    return const TransactionFilter();
  }

  // Los notifiers de Riverpod exponen el cambio como método, no como setter.
  // ignore: use_setters_to_change_properties
  void set(TransactionFilter f) => state = f;

  /// Quita la búsqueda y los filtros sin cambiar de mes.
  void reset() => state = state.cleared;
}

/// Mes y búsqueda de los movimientos de una sola cuenta: no toca los filtros
/// de la pestaña, y se olvida al salir.
final NotifierProviderFamily<AccountFilterNotifier, TransactionFilter, String>
accountFilterProvider = NotifierProvider.autoDispose
    .family<AccountFilterNotifier, TransactionFilter, String>(
      AccountFilterNotifier.new,
    );

class AccountFilterNotifier extends Notifier<TransactionFilter> {
  AccountFilterNotifier(this.accountId);

  final String accountId;

  @override
  TransactionFilter build() => const TransactionFilter();

  // Los notifiers de Riverpod exponen el cambio como método, no como setter.
  // ignore: use_setters_to_change_properties
  void set(TransactionFilter f) => state = f;
}

/// Los movimientos de una lista, listos para filtrar. Lo pesado (preparar el
/// texto para buscar) se hace una vez y no en cada letra.
class TransactionsSource {
  TransactionsSource({
    required this.all,
    required this.accounts,
    required this.now,
    this.stale = false,
  });

  /// Del más reciente al más antiguo.
  final List<Transaction> all;
  final List<Account> accounts;
  final DateTime now;

  /// La última actualización falló: se ve lo anterior.
  final bool stale;

  late final Map<String, String> _names = {
    for (final a in accounts) a.id: a.shortName,
  };
  late final Map<String, String> _text = {
    for (final t in all) t.id: searchTextOf(t, _names[t.accountId] ?? ''),
  };

  List<Transaction> matching(TransactionFilter f) => applyFilter(
    all,
    f,
    scope: Scope.all,
    now: now,
    accountName: (id) => _names[id] ?? '',
    searchText: (t) => _text[t.id]!,
  );

  TransactionsView view(TransactionFilter f) {
    final shown = matching(f);
    final month = f.monthOn(now);
    final next = monthStart(month, 1);
    // Los más recientes van primero: el último que cumple es el más antiguo.
    final before = all.where((t) => t.date.isBefore(month)).firstOrNull;
    final after = all.where((t) => !t.date.isBefore(next)).lastOrNull;
    return TransactionsView(
      source: this,
      filter: f,
      flow: PeriodFlow.of(all, f, now),
      groups: groupByDay(shown, now),
      totals: FlowTotals.of(shown),
      count: shown.length,
      earlier: before == null ? null : monthStart(before.date),
      later: after != null
          ? monthStart(after.date)
          : month.isBefore(monthStart(now))
          ? monthStart(now)
          : null,
      elsewhere: f.isPartial && f.range != DateRange.all
          ? matching(f.copyWith(range: DateRange.all)).length - shown.length
          : 0,
    );
  }
}

/// Lo que muestra una lista de movimientos.
@immutable
class TransactionsView {
  TransactionsView({
    required this.source,
    required this.filter,
    required this.flow,
    required this.groups,
    required this.totals,
    required this.count,
    required this.earlier,
    required this.later,
    required this.elsewhere,
  });

  final TransactionsSource source;
  final TransactionFilter filter;

  /// La cifra del período: no cambia al buscar ni al filtrar.
  final PeriodFlow flow;
  final List<DayGroup> groups;

  /// De lo que se ve en la lista.
  final FlowTotals totals;
  final int count;

  /// El mes anterior y el siguiente con movimientos; `null` si no hay.
  final DateTime? earlier;
  final DateTime? later;

  /// Cuántos más cumplen la búsqueda o el filtro en otras fechas.
  final int elsewhere;

  /// Encabezados de día y movimientos en una sola lista, para construir solo
  /// lo que se ve.
  late final List<Object> entries = [
    for (final g in groups) ...[g, ...g.items],
  ];

  List<Account> get accounts => source.accounts;
  DateTime get now => source.now;

  /// Nunca ha habido un movimiento aquí.
  bool get isEmpty => source.all.isEmpty;
}

final transactionsSourceProvider = Provider<AsyncValue<TransactionsSource>>((
  ref,
) {
  final scope = ref.watch(scopeProvider);
  return _source(ref, (t) => t.ownership.visibleIn(scope));
});

final transactionsViewProvider = Provider<AsyncValue<TransactionsView>>((ref) {
  final filter = ref.watch(transactionFilterProvider);
  return ref.watch(transactionsSourceProvider).whenData((s) => s.view(filter));
});

final ProviderFamily<AsyncValue<TransactionsView>, String>
accountTransactionsViewProvider = Provider.autoDispose
    .family<AsyncValue<TransactionsView>, String>((ref, id) {
      final filter = ref.watch(accountFilterProvider(id));
      return _source(
        ref,
        (t) => t.accountId == id,
      ).whenData((s) => s.view(filter));
    });

AsyncValue<TransactionsSource> _source(
  Ref ref,
  bool Function(Transaction t) test,
) {
  final txs = ref.watch(transactionsProvider);
  final accounts = ref.watch(accountsProvider);
  final now = ref.watch(nowProvider);
  final sources = [txs, accounts];
  return combineAsync(
    sources,
    () => TransactionsSource(
      all: txs.requireValue.where(test).toList(),
      accounts: accounts.requireValue,
      now: now,
      stale: anyStale(sources),
    ),
  );
}

/// Traslados detectados que esperan confirmación, en todas las cuentas: suelen
/// pasar entre lo personal y el negocio.
final transfersToReviewProvider = Provider<AsyncValue<List<Transaction>>>(
  (ref) => ref
      .watch(transactionsProvider)
      .whenData((list) => list.where((t) => t.needsReview).toList()),
);

/// Un movimiento por id (para el detalle). `null` si ya no existe.
final ProviderFamily<AsyncValue<Transaction?>, String> transactionByIdProvider =
    Provider.family<AsyncValue<Transaction?>, String>((ref, id) {
      return ref
          .watch(transactionsProvider)
          .whenData((list) => list.where((t) => t.id == id).firstOrNull);
    });

/// Contexto que sigue vivo cuando se cierra la pantalla: sirve para avisar y
/// deshacer desde donde la persona haya quedado.
BuildContext lastingContext(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).context;

/// Hace un cambio y avisa, con "Deshacer" si se puede. Si falla, dice qué no se
/// hizo. [context] tiene que durar más que la pantalla si esta se cierra.
Future<bool> changeAndTell(
  BuildContext context,
  Future<void> Function() change, {
  required String done,
  Future<void> Function()? undo,
  String failed = 'No pudimos guardar el cambio. Intenta de nuevo.',
}) async {
  final ok = await runOrExplain(context, change, failed: failed);
  if (!ok || !context.mounted) return ok;
  showToast(
    context,
    done,
    actionLabel: undo == null ? null : 'Deshacer',
    onAction: undo == null
        ? null
        : () => unawaited(
            runOrExplain(
              context,
              undo,
              failed: 'No pudimos deshacerlo. Intenta de nuevo.',
            ),
          ),
  );
  return ok;
}

/// [changeAndTell] para un movimiento: `undo` es como estaba antes.
Future<bool> saveTransaction(
  BuildContext context,
  WidgetRef ref,
  Transaction updated, {
  required String done,
  Transaction? undo,
}) {
  final repo = ref.read(transactionsRepositoryProvider);
  return changeAndTell(
    lastingContext(context),
    () => repo.update(updated),
    done: done,
    undo: undo == null ? null : () => repo.update(undo),
  );
}
