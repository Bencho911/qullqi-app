import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

/// Cuánto te deben y cuánto debes entre grupos y deudas con otras personas.
///
/// `null` mientras no se sepa todo: decir "te deben $45.000" sin los grupos
/// sería una cifra a medias.
final peopleBalanceProvider = Provider<DebtTotals?>((ref) {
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
  }).value;
});
