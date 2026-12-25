import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/privacy/domain/data_export.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Las fuentes de la copia. Lo del negocio va aunque esté oculto: ocultar no
/// borra.
final List<ProviderBase<Object?>> myDataSources = [
  accountsProvider,
  transactionsProvider,
  commitmentsProvider,
  budgetsProvider,
  goalsProvider,
  investmentsProvider,
  groupsProvider,
  sharedExpensesProvider,
  settlementsProvider,
  personDebtsProvider,
  sharedGoalsProvider,
  invoicesProvider,
  invoiceTemplatesProvider,
  quotesProvider,
  paymentLinksProvider,
  billsProvider,
  accountantInvitesProvider,
];

/// La copia lista para sacar.
@immutable
class MyData {
  const MyData({required this.export, required this.movementsCsv});

  final DataExport export;

  /// Los movimientos en un archivo que se abre en Excel. Se arma al pedirlo.
  final String Function() movementsCsv;
}

/// La copia de tus datos, solo cuando llegaron todas las fuentes: una copia a
/// medias parece completa y no lo es.
final myDataProvider = Provider<AsyncValue<MyData>>((ref) {
  final accounts = ref.watch(accountsProvider);
  final transactions = ref.watch(transactionsProvider);
  final commitments = ref.watch(commitmentsProvider);
  final budgets = ref.watch(budgetsProvider);
  final goals = ref.watch(goalsProvider);
  final investments = ref.watch(investmentsProvider);
  final groups = ref.watch(groupsProvider);
  final expenses = ref.watch(sharedExpensesProvider);
  final settlements = ref.watch(settlementsProvider);
  final debts = ref.watch(personDebtsProvider);
  final sharedGoals = ref.watch(sharedGoalsProvider);
  final invoices = ref.watch(invoicesProvider);
  final templates = ref.watch(invoiceTemplatesProvider);
  final quotes = ref.watch(quotesProvider);
  final links = ref.watch(paymentLinksProvider);
  final bills = ref.watch(billsProvider);
  final accountants = ref.watch(accountantInvitesProvider);
  final user = ref.watch(currentUserProvider);
  final now = ref.watch(nowProvider);
  final rules = ref.watch(categoryRulesProvider);

  return combineAsync(
    [
      accounts,
      transactions,
      commitments,
      budgets,
      goals,
      investments,
      groups,
      expenses,
      settlements,
      debts,
      sharedGoals,
      invoices,
      templates,
      quotes,
      links,
      bills,
      accountants,
    ],
    () {
      final names = {for (final a in accounts.requireValue) a.id: a.shortName};
      return MyData(
        export: buildDataExport(
          user: user,
          now: now,
          accounts: accounts.requireValue,
          transactions: transactions.requireValue,
          commitments: commitments.requireValue,
          budgets: budgets.requireValue,
          goals: goals.requireValue,
          rules: rules,
          investments: investments.requireValue,
          groups: groups.requireValue,
          groupExpenses: expenses.requireValue,
          settlements: settlements.requireValue,
          personDebts: debts.requireValue,
          sharedGoals: sharedGoals.requireValue,
          invoices: invoices.requireValue,
          invoiceTemplates: templates.requireValue,
          quotes: quotes.requireValue,
          paymentLinks: links.requireValue,
          bills: bills.requireValue,
          accountants: accountants.requireValue,
        ),
        movementsCsv: () =>
            transactionsCsv(transactions.requireValue, (id) => names[id] ?? id),
      );
    },
  );
});
