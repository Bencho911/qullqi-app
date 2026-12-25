import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

/// Un grupo con sus cuentas hechas.
@immutable
class GroupAccount {
  const GroupAccount({
    required this.group,
    required this.expenses,
    required this.payments,
    required this.balances,
    required this.transfers,
  });

  factory GroupAccount.of(
    SharedGroup group,
    List<SharedExpense> expenses,
    List<Settlement> payments,
  ) {
    final balances = balancesOf(group, expenses, payments);
    return GroupAccount(
      group: group,
      expenses: _newestFirst(
        expenses,
        group.id,
        (e) => e.groupId,
        (e) => e.date,
      ),
      payments: _newestFirst(
        payments,
        group.id,
        (s) => s.groupId,
        (s) => s.date,
      ),
      balances: balances,
      transfers: simplifyDebts(balances),
    );
  }

  final SharedGroup group;

  /// Del más reciente al más antiguo, igual que [payments].
  final List<SharedExpense> expenses;
  final List<Settlement> payments;

  /// Positivo, le deben; negativo, debe.
  final Map<String, int> balances;

  /// Lo que falta pagar para que todos queden a mano.
  final List<Transfer> transfers;

  /// Cómo vas tú en este grupo.
  int get mine => balances[meId] ?? 0;
  int get spent => expenses.fold(0, (sum, e) => sum + e.amount);

  /// Alguien del grupo, aunque ya haya salido.
  Person person(String id) =>
      group.member(id) ?? Person(id: id, name: 'Alguien que ya no está');

  static List<T> _newestFirst<T>(
    List<T> all,
    String groupId,
    String Function(T) groupOf,
    DateTime Function(T) dateOf,
  ) {
    // Con el índice de por medio, lo de un mismo día conserva su orden.
    final mine =
        [
          for (final (i, item) in all.indexed)
            if (groupOf(item) == groupId) (i, item),
        ]..sort((a, b) {
          final byDate = dateOf(b.$2).compareTo(dateOf(a.$2));
          return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
        });
    return [for (final (_, item) in mine) item];
  }
}

/// Lo que hace falta para sacar las cuentas de los grupos.
final List<ProviderBase<Object?>> groupSources = [
  groupsProvider,
  sharedExpensesProvider,
  settlementsProvider,
];

/// Los grupos con sus cuentas. Sin los gastos o sin los pagos no hay cifra:
/// una deuda calculada a medias es una cifra falsa.
final groupAccountsProvider = Provider<AsyncValue<List<GroupAccount>>>((ref) {
  final groups = ref.watch(groupsProvider);
  final expenses = ref.watch(sharedExpensesProvider);
  final payments = ref.watch(settlementsProvider);
  return combineAsync(
    [groups, expenses, payments],
    () => [
      for (final g in groups.requireValue)
        GroupAccount.of(g, expenses.requireValue, payments.requireValue),
    ],
  );
});

/// Una cuenta abierta: un grupo donde no estás a mano, o una persona con
/// deudas pendientes contigo.
@immutable
class OpenAccount {
  const OpenAccount({
    required this.name,
    required this.net,
    this.group,
    this.debts = const [],
  });

  /// El grupo o la persona.
  final String name;

  /// Positivo, te deben; negativo, debes.
  final int net;
  final GroupAccount? group;
  final List<PersonDebt> debts;
}

/// Lo que tienes con otras personas: cuánto te deben, cuánto debes y con
/// quién.
@immutable
class SharingOverview {
  const SharingOverview({
    required this.groups,
    required this.debts,
    required this.totals,
    required this.open,
  });

  factory SharingOverview.of(
    List<GroupAccount> groups,
    List<PersonDebt> debts,
  ) {
    final own = DebtTotals.of(debts);
    var owedToMe = own.owedToMe;
    var iOwe = own.iOwe;
    for (final g in groups) {
      if (g.mine > 0) owedToMe += g.mine;
      if (g.mine < 0) iOwe -= g.mine;
    }

    // Varias deudas con la misma persona son una sola cuenta con ella.
    final byPerson = <String, List<PersonDebt>>{};
    for (final d in debts.where((d) => !d.settled)) {
      byPerson.putIfAbsent(d.person.toLowerCase(), () => []).add(d);
    }
    final open =
        [
            for (final g in groups)
              OpenAccount(name: g.group.name, net: g.mine, group: g),
            for (final own in byPerson.values)
              OpenAccount(
                name: own.first.person,
                net: DebtTotals.of(own).net,
                debts: own,
              ),
          ]
          ..removeWhere((a) => a.net == 0)
          ..sort((a, b) => b.net.abs().compareTo(a.net.abs()));

    return SharingOverview(
      groups: groups,
      debts: debts,
      totals: DebtTotals(owedToMe: owedToMe, iOwe: iOwe),
      open: open,
    );
  }

  final List<GroupAccount> groups;
  final List<PersonDebt> debts;
  final DebtTotals totals;

  /// Lo que falta para quedar a mano, de mayor a menor.
  final List<OpenAccount> open;

  /// Aún no comparte cuentas con nadie.
  bool get empty => groups.isEmpty && debts.isEmpty;
}

/// Las fuentes de [sharingOverviewProvider], para reintentar.
final List<ProviderBase<Object?>> sharingSources = [
  ...groupSources,
  personDebtsProvider,
];

final sharingOverviewProvider = Provider<AsyncValue<SharingOverview>>((ref) {
  final groups = ref.watch(groupAccountsProvider);
  final debts = ref.watch(personDebtsProvider);
  return combineAsync([
    groups,
    debts,
  ], () => SharingOverview.of(groups.requireValue, debts.requireValue));
});

/// Con quiénes has compartido algo, para no volver a escribir sus nombres.
/// De lo más reciente a lo más antiguo y sin repetir.
final knownPeopleProvider = Provider<List<String>>((ref) {
  final seen = <String>{};
  return [
    // Aquí sí sirve lo que haya: son sugerencias, no cuentas.
    for (final g in ref.watch(groupsProvider).value ?? const <SharedGroup>[])
      for (final m in g.members)
        if (!m.isMe) m.name,
    for (final d
        in ref.watch(personDebtsProvider).value ?? const <PersonDebt>[])
      d.person,
    for (final g
        in ref.watch(sharedGoalsProvider).value ?? const <SharedGoal>[])
      for (final m in g.members)
        if (!m.isMe) m.name,
  ].where((name) => seen.add(name.toLowerCase())).toList();
});
