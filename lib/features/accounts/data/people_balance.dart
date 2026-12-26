import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

/// De dónde sale [peopleBalanceProvider].
final List<ProviderBase<Object?>> peopleSources = [
  groupsProvider,
  sharedExpensesProvider,
  settlementsProvider,
  personDebtsProvider,
];

/// Cuánto te deben y cuánto debes entre grupos y deudas con otras personas.
///
/// Espera a tenerlo todo: decir "te deben $45.000" sin los grupos sería una
/// cifra a medias. Y si algo falla es una falla: no es lo mismo que no tener
/// cuentas con nadie.
final peopleBalanceProvider = Provider<AsyncValue<DebtTotals>>((ref) {
  final groups = ref.watch(groupsProvider);
  final expenses = ref.watch(sharedExpensesProvider);
  final settlements = ref.watch(settlementsProvider);
  final debts = ref.watch(personDebtsProvider);
  return combineAsync([groups, expenses, settlements, debts], () {
    final open = DebtTotals.of(debts.requireValue);
    var owedToMe = open.owedToMe;
    var iOwe = open.iOwe;
    for (final g in groups.requireValue) {
      final mine = balancesOf(
        g,
        expenses.requireValue,
        settlements.requireValue,
      )[meId]!;
      if (mine > 0) {
        owedToMe += mine;
      } else {
        iOwe -= mine;
      }
    }
    return DebtTotals(owedToMe: owedToMe, iOwe: iOwe);
  });
});
