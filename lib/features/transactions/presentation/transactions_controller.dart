import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show NotifierProviderFamily, ProviderFamily;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/ledger.dart';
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
    // Las cuentas que no se ven en la otra vista se sueltan. El mes y lo demás
    // siguen, para comparar lo personal con el negocio.
    ref.listen(scopeProvider, (_, scope) {
      if (scope == Scope.all || state.accountIds.isEmpty) return;
      final accounts = ref.read(accountsProvider).value ?? const <Account>[];
      state = state.copyWith(
        accountIds: {
          for (final a in accounts)
            if (state.accountIds.contains(a.id) && a.ownership.visibleIn(scope))
              a.id,
        },
      );
    });
    // La que se quitó de Inti también: sin ella, una parte del gasto se leería
    // como si fuera todo.
    ref.listen(accountsProvider, (_, next) {
      final all = next.value;
      if (all == null) return;
      final left = {
        for (final a in all)
          if (state.accountIds.contains(a.id)) a.id,
      };
      if (left.length == state.accountIds.length) return;
      state = state.copyWith(accountIds: left);
    });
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

/// Lo que se ve de un período sin importar lo que se busque en él.
typedef _Period = ({PeriodFlow flow, DateTime? earlier, DateTime? later});

/// Los movimientos de una lista, listos para filtrar. Lo pesado (preparar el
/// texto para buscar, la cifra y su gráfica) se hace una vez y no en cada
/// letra.
class TransactionsSource {
  TransactionsSource({
    required this.all,
    required this.accounts,
    required this.now,
    this.others = const [],
    this.within,
  });

  /// Del más reciente al más antiguo.
  final List<Transaction> all;

  /// Los que la vista deja por fuera: en Personal, los del negocio. Solo sirven
  /// para decir dónde están cuando aquí no hay nada.
  final List<Transaction> others;
  final List<Account> accounts;
  final DateTime now;

  /// La cuenta, si la lista es la de una sola.
  final String? within;

  late final Map<String, String> _names = {
    for (final a in accounts) a.id: a.shortName,
  };

  /// El texto donde se busca, por movimiento.
  final Map<String, String> _text = {};

  /// El último período que se vio.
  _Period? _period;

  String _nameOf(String accountId) => _names[accountId] ?? '';

  /// Un traslado también se encuentra por la cuenta a la que llegó.
  String _textOf(Transaction t) => _text[t.id] ??= searchTextOf(
    t,
    [t.accountId, ?t.counterpartId].map(_nameOf).join(' '),
  );

  List<Transaction> _matchingIn(List<Transaction> list, TransactionFilter f) =>
      applyFilter(
        list,
        f,
        scope: Scope.all,
        now: now,
        accountName: _nameOf,
        searchText: _textOf,
      );

  List<Transaction> matching(TransactionFilter f) => _matchingIn(all, f);

  /// Cuántos de [others] cumplen lo mismo.
  int matchingOthers(TransactionFilter f) => _matchingIn(others, f).length;

  /// La cifra, su gráfica y los meses vecinos. Buscar no los cambia: solo se
  /// calculan al pedir ver otra cosa.
  _Period _periodOf(TransactionFilter f) {
    final last = _period;
    if (last != null && last.flow.filter.picksLike(f)) return last;
    final month = f.monthOn(now);
    final next = monthStart(month, 1);
    // Los más recientes van primero: el último que cumple es el más antiguo.
    final before = all.where((t) => t.date.isBefore(month)).firstOrNull;
    final after = all.where((t) => !t.date.isBefore(next)).lastOrNull;
    return _period = (
      flow: PeriodFlow.of(
        all,
        f.copyWith(query: ''),
        now,
        accountName: _nameOf,
        within: within,
        owner: accounts.where((a) => a.id == within).firstOrNull?.ownership,
      ),
      earlier: before == null ? null : monthStart(before.date),
      later: after != null
          ? monthStart(after.date)
          : month.isBefore(monthStart(now))
          ? monthStart(now)
          : null,
    );
  }

  TransactionsView view(TransactionFilter f) {
    final shown = matching(f);
    final period = _periodOf(f);
    return TransactionsView(
      source: this,
      filter: f,
      flow: period.flow,
      groups: groupByDay(shown, now),
      totals: FlowTotals.of(shown),
      count: shown.length,
      earlier: period.earlier,
      later: period.later,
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

  /// La cifra de lo que se pidió ver. Los filtros la cambian; buscar, no.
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

  /// Cuántos cumplen lo mismo por fuera de la vista (Personal o Negocio).
  late final int hidden = source.matchingOthers(filter);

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
  // Con el negocio oculto no se nombra lo que hay en él.
  final business = ref.watch(currentUserProvider.select((u) => u.hasBusiness));
  return _source(
    ref,
    (t) => t.ownership.visibleIn(scope),
    keepOthers: business && scope != Scope.all,
  );
});

final transactionsViewProvider = Provider<AsyncValue<TransactionsView>>((ref) {
  final filter = ref.watch(transactionFilterProvider);
  final source = ref.watch(transactionsSourceProvider);
  return combineAsync([source], () => source.requireValue.view(filter));
});

/// Los movimientos de una cuenta. Aparte de su filtro, para no prepararlos otra
/// vez en cada letra que se escribe en el buscador.
final ProviderFamily<AsyncValue<TransactionsSource>, String>
accountTransactionsSourceProvider = Provider.autoDispose
    .family<AsyncValue<TransactionsSource>, String>(
      (ref, id) => _source(ref, (t) => t.touches(id), within: id),
    );

final ProviderFamily<AsyncValue<TransactionsView>, String>
accountTransactionsViewProvider = Provider.autoDispose
    .family<AsyncValue<TransactionsView>, String>((ref, id) {
      final filter = ref.watch(accountFilterProvider(id));
      final source = ref.watch(accountTransactionsSourceProvider(id));
      return combineAsync([source], () => source.requireValue.view(filter));
    });

AsyncValue<TransactionsSource> _source(
  Ref ref,
  bool Function(Transaction t) test, {
  bool keepOthers = false,
  String? within,
}) {
  final txs = ref.watch(transactionsProvider);
  final accounts = ref.watch(accountsProvider);
  final now = ref.watch(nowProvider);
  return combineAsync(
    [txs, accounts],
    () => TransactionsSource(
      all: txs.requireValue.where(test).toList(),
      others: keepOthers
          ? txs.requireValue.where((t) => !test(t)).toList()
          : const [],
      accounts: accounts.requireValue,
      now: now,
      within: within,
    ),
  );
}

/// Traslados detectados que esperan confirmación, en todas las cuentas: suelen
/// pasar entre lo personal y el negocio. Con el negocio oculto, solo los
/// personales.
final transfersToReviewProvider = Provider<AsyncValue<List<Transaction>>>((
  ref,
) {
  final txs = ref.watch(transactionsProvider);
  final business = ref.watch(currentUserProvider.select((u) => u.hasBusiness));
  return combineAsync(
    [txs],
    () => [
      for (final t in txs.requireValue)
        if (t.needsReview && (business || t.ownership == Ownership.personal)) t,
    ],
  );
});

/// Un movimiento por id (para el detalle). `null` si ya no existe.
final ProviderFamily<AsyncValue<Transaction?>, String> transactionByIdProvider =
    Provider.family<AsyncValue<Transaction?>, String>((ref, id) {
      final txs = ref.watch(transactionsProvider);
      return combineAsync([
        txs,
      ], () => txs.requireValue.where((t) => t.id == id).firstOrNull);
    });

/// [changeAndTell] para un movimiento que pasa de [before] a [after], con lo
/// que eso cambie en los saldos.
Future<bool> saveTransaction(
  BuildContext context,
  WidgetRef ref, {
  required Transaction before,
  required Transaction after,
  required String done,
}) {
  final ledger = ref.read(ledgerProvider);
  return changeAndTell(
    context,
    () => ledger.change(before, after),
    done: done,
    undo: () => ledger.change(after, before),
    undone: '${before.title} quedó como estaba',
  );
}
