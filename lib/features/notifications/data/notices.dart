import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/storage/stored_set.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Fuentes de los avisos (para reintentar si alguna falla).
final List<ProviderBase<Object?>> noticeSources = [
  accountsProvider,
  commitmentsProvider,
  transactionsProvider,
  budgetsProvider,
  invoicesProvider,
  investmentsProvider,
  billsProvider,
];

/// Avisos que la persona dio por resueltos sin que cambiara nada en sus datos:
/// "fueron dos compras", "ya sé que vence".
final dismissedNoticesProvider =
    NotifierProvider<DismissedNoticesNotifier, Set<String>>(
      DismissedNoticesNotifier.new,
    );

class DismissedNoticesNotifier extends StoredSet {
  DismissedNoticesNotifier() : super('notices_dismissed');
}

/// Avisos vigentes, ya filtrados por lo que la persona eligió recibir y por lo
/// que ya dio por resuelto.
final noticesProvider = Provider<AsyncValue<List<Notice>>>((ref) {
  final dismissed = ref.watch(dismissedNoticesProvider);
  return ref
      .watch(_allNoticesProvider)
      .whenData(
        (all) => [
          for (final n in all)
            if (!dismissed.contains(n.id)) n,
        ],
      );
});

final _allNoticesProvider = Provider<AsyncValue<List<Notice>>>((ref) {
  final accounts = ref.watch(accountsProvider);
  final commitments = ref.watch(openCommitmentsProvider);
  final transactions = ref.watch(transactionsProvider);
  final budgets = ref.watch(budgetsProvider);
  final invoices = ref.watch(invoicesProvider);
  final investments = ref.watch(investmentsProvider);
  final bills = ref.watch(billsProvider);
  final taxDocument = ref.watch(taxDocumentProvider);
  final now = ref.watch(nowProvider);

  return combineAsync(
    [
      accounts,
      commitments,
      transactions,
      budgets,
      invoices,
      investments,
      bills,
    ],
    () {
      final txs = transactions.requireValue;
      return buildNotices(
        now: now,
        accounts: accounts.requireValue,
        commitments: commitments.requireValue,
        reconcile: ref.watch(reconcileSuggestionsProvider).value ?? const [],
        transactions: txs,
        budgets: budgets.requireValue,
        invoices: invoices.requireValue,
        investments: investments.requireValue,
        recurring: ref.watch(recurringProvider).value ?? const [],
        anomalies: detectAnomalies(txs, now),
        obligations: taxDocument == null
            ? const []
            : buildTaxCalendar(
                document: taxDocument,
                now: now,
                hasBusiness: ref.watch(currentUserProvider).hasBusiness,
              ),
        hasBusiness: ref.watch(currentUserProvider).hasBusiness,
        enabled: ref.watch(noticePrefsProvider),
      );
    },
  );
});

/// Avisos que la persona ya vio (se recuerda en el teléfono).
final seenNoticesProvider = NotifierProvider<SeenNoticesNotifier, Set<String>>(
  SeenNoticesNotifier.new,
);

class SeenNoticesNotifier extends Notifier<Set<String>> {
  static const _key = 'notices_seen';

  @override
  Set<String> build() =>
      (ref.read(sharedPreferencesProvider).getStringList(_key) ?? const [])
          .toSet();

  /// Marca como vistos [ids]. Solo se guardan los vigentes, para que la
  /// lista no crezca sin fin.
  Future<void> markSeen(Iterable<String> ids) async {
    final next = ids.toSet();
    if (next.difference(state).isEmpty && state.length == next.length) return;
    state = next;
    await ref.read(sharedPreferencesProvider).setStringList(_key, [...next]);
  }
}

/// Lo que hay que resolver en toda la plata: el número de la campana. Baja
/// cuando se resuelve, no por haberlo mirado.
final pendingNoticesCountProvider = Provider<int>(
  (ref) => (ref.watch(noticesProvider).value ?? const <Notice>[])
      .where((n) => n.actionable)
      .length,
);

/// Novedades que aún no se han visto.
final unreadNotificationsProvider = Provider<int>((ref) {
  final notices = ref.watch(noticesProvider).value ?? const <Notice>[];
  final seen = ref.watch(seenNoticesProvider);
  return notices.where((n) => !seen.contains(n.id)).length;
});
