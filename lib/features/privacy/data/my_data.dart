import 'package:flutter/material.dart' show ThemeMode, immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/privacy/domain/data_export.dart';
import 'package:inti/features/profile/data/devices_repository.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';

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
  otherDevicesProvider,
];

/// La copia lista para sacar.
@immutable
class MyData {
  const MyData({required this.export, required this.movementsCsv});

  final DataExport export;

  /// Los movimientos en un archivo que se abre en Excel. Se arma al pedirlo.
  final String Function() movementsCsv;
}

/// Cómo tiene la app. Vive en el teléfono, y la persona lo escribió.
final _settingsProvider = Provider<Map<String, Object?>>((ref) {
  final notices = ref.watch(noticePrefsProvider);
  final push = ref.watch(pushPrefsProvider);
  return {
    'avisos_encendidos': [
      for (final k in NoticeKind.values)
        if (notices.contains(k)) k.title,
    ],
    'avisos_en_el_telefono': push.enabled,
    'horas_de_silencio': push.quiet.label,
    'huella_o_rostro': ref.watch(biometricsEnabledProvider),
    'montos_en_los_widgets': ref.watch(widgetAmountsProvider),
    'vista': ref.watch(scopeProvider).label,
    'apariencia': switch (ref.watch(themeModeProvider)) {
      ThemeMode.system => 'Automática',
      ThemeMode.light => 'Día',
      ThemeMode.dark => 'Noche',
    },
    'vibracion': ref.watch(hapticsEnabledProvider),
  };
});

/// Lo que ya respondió y no se le vuelve a preguntar.
final _answersProvider = Provider<Map<String, Iterable<String>>>(
  (ref) => {
    'avisos_vistos': ref.watch(seenNoticesProvider),
    'avisos_resueltos': ref.watch(dismissedNoticesProvider),
    'cobros_que_no_se_repiten': ref.watch(dismissedChargesProvider),
    'pagos_que_ya_hizo': ref.watch(settledPaymentsProvider),
    'depositos_que_no_eran_de_esa_factura': ref.watch(
      dismissedReconcileProvider,
    ),
  },
);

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
  final devices = ref.watch(otherDevicesProvider);
  final user = ref.watch(currentUserProvider);
  final now = ref.watch(nowProvider);
  final rules = ref.watch(categoryRulesProvider);
  final document = ref.watch(taxDocumentProvider);
  final settings = ref.watch(_settingsProvider);
  final answers = ref.watch(_answersProvider);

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
      devices,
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
          devices: devices.requireValue,
          taxDocument: document,
          settings: settings,
          answers: answers,
        ),
        movementsCsv: () =>
            transactionsCsv(transactions.requireValue, (id) => names[id] ?? id),
      );
    },
  );
});
