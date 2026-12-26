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
        expenses.where((e) => e.groupId == group.id),
        (e) => e.date,
      ),
      payments: _newestFirst(
        payments.where((s) => s.groupId == group.id),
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

  int balanceOf(Person p) => balances[p.id] ?? 0;

  /// Gastos y pagos en una sola historia, del más reciente al más antiguo.
  List<GroupEvent> get log => _newestFirst([
    for (final s in payments) PaymentEvent(s),
    for (final e in expenses) ExpenseEvent(e),
  ], (e) => e.date);
}

/// Del más reciente al más antiguo. Lo de un mismo día conserva su orden.
List<T> _newestFirst<T>(Iterable<T> items, DateTime Function(T) dateOf) {
  final sorted = items.indexed.toList()
    ..sort((a, b) {
      final byDate = dateOf(b.$2).compareTo(dateOf(a.$2));
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });
  return [for (final (_, item) in sorted) item];
}

/// Algo que pasó en un grupo.
@immutable
sealed class GroupEvent {
  const GroupEvent();

  DateTime get date;
}

class ExpenseEvent extends GroupEvent {
  const ExpenseEvent(this.expense);

  final SharedExpense expense;

  @override
  DateTime get date => expense.date;
}

class PaymentEvent extends GroupEvent {
  const PaymentEvent(this.payment);

  final Settlement payment;

  @override
  DateTime get date => payment.date;
}

/// Lo que te deben y lo que debes, sumando [groups].
DebtTotals groupTotals(Iterable<GroupAccount> groups) {
  var owedToMe = 0;
  var iOwe = 0;
  for (final g in groups) {
    if (g.mine > 0) owedToMe += g.mine;
    if (g.mine < 0) iOwe -= g.mine;
  }
  return DebtTotals(owedToMe: owedToMe, iOwe: iOwe);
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
    final shared = groupTotals(groups);

    // Varias deudas con la misma persona son una sola cuenta con ella.
    final byPerson = <String, List<PersonDebt>>{};
    for (final d in debts.where((d) => !d.settled)) {
      byPerson.putIfAbsent(nameKey(d.person), () => []).add(d);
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
      totals: DebtTotals(
        owedToMe: own.owedToMe + shared.owedToMe,
        iOwe: own.iOwe + shared.iOwe,
      ),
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
  // Aquí sí sirve lo que haya: son sugerencias, no cuentas.
  final groups = ref.watch(groupsProvider).value ?? const <SharedGroup>[];
  return [
    for (final g in groups)
      for (final m in g.members)
        if (!m.isMe) m.name,
    for (final d
        in ref.watch(personDebtsProvider).value ?? const <PersonDebt>[])
      d.person,
    for (final g
        in ref.watch(sharedGoalsProvider).value ?? const <SharedGoal>[])
      for (final m in g.members)
        if (!m.isMe) m.name,
    // De último, quienes ya salieron de un grupo.
    for (final g in groups)
      for (final m in g.former) m.name,
  ].where((name) => seen.add(nameKey(name))).toList();
});
