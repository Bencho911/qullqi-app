import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/home/domain/forecast.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Lo que muestra el Inicio para la vista activa.
@immutable
class HomeData {
  const HomeData({
    required this.scope,
    required this.now,
    required this.summary,
    required this.byOwnership,
    required this.accounts,
    required this.recent,
    required this.needsReconnect,
    required this.hasAnyAccount,
    required this.business,
    required this.forecast,
    this.stale = false,
    this.netWorthIncomplete = false,
  });

  final Scope scope;
  final DateTime now;
  final MoneySummary summary;

  /// Disponible de cada ámbito (para el reparto en la vista Todo).
  final Map<Ownership, int> byOwnership;

  /// Cuentas de la vista: primero las líquidas, luego las tarjetas.
  final List<Account> accounts;
  final List<Transaction> recent;

  /// Cuentas de la vista con el permiso vencido.
  final List<Account> needsReconnect;

  /// Si la persona tiene al menos una cuenta (en cualquier vista).
  final bool hasAnyAccount;

  /// Utilidad, cobros e IVA del negocio en el mes.
  final BusinessMonth business;

  /// Cuánto puedes gastar por día y cómo terminarías el mes.
  final MonthForecast forecast;

  /// La última actualización falló: se ve lo anterior.
  final bool stale;

  /// No se pudieron cargar las inversiones: el patrimonio está incompleto.
  final bool netWorthIncomplete;

  static const recentCount = 4;
}

/// Los pagos fijos más el IVA estimado del bimestre, que es un pago próximo
/// del negocio.
List<Commitment> withIvaCommitment(
  List<Commitment> commitments,
  BusinessMonth business,
) {
  final iva = business.iva;
  return [
    ...commitments,
    if (iva.toPay > 0)
      Commitment(
        id: 'iva',
        title: 'IVA de ${iva.label}',
        amount: iva.toPay,
        due: iva.due,
        ownership: Ownership.business,
        kind: CommitmentKind.tax,
      ),
  ];
}

/// Lo que necesita el Inicio (para reintentar si algo falla).
final List<ProviderBase<Object?>> homeSources = [
  accountsProvider,
  commitmentsProvider,
  transactionsProvider,
  invoicesProvider,
  billsProvider,
  investmentsProvider,
];

/// Combina las fuentes del Inicio.
///
/// El disponible solo se muestra con todo lo que lo compone: si faltan las
/// cuentas por pagar, la cifra subiría y nadie lo notaría. Las inversiones
/// solo suman al patrimonio y no lo frenan.
final homeDataProvider = Provider<AsyncValue<HomeData>>((ref) {
  final accounts = ref.watch(accountsProvider);
  final commitments = ref.watch(commitmentsProvider);
  final transactions = ref.watch(transactionsProvider);
  final invoices = ref.watch(invoicesProvider);
  final bills = ref.watch(billsProvider);
  final investments = ref.watch(investmentsProvider);
  final scope = ref.watch(scopeProvider);
  final now = ref.watch(nowProvider);
  final sources = [accounts, commitments, transactions, invoices, bills];

  return combineAsync(sources, () {
    final allAccounts = accounts.requireValue;
    final business = BusinessMonth.of(
      invoices.requireValue,
      transactions.requireValue,
      now,
    );
    // Las cuentas por pagar abiertas del negocio cuentan como pagos próximos.
    final allCommitments = withBillCommitments(
      withIvaCommitment(commitments.requireValue, business),
      bills.requireValue,
    );
    final allInvestments = investments.value ?? const [];
    MoneySummary summaryFor(Scope s) => MoneySummary.compute(
      accounts: allAccounts,
      commitments: allCommitments,
      investments: allInvestments,
      scope: s,
      now: now,
    );

    final visible =
        allAccounts.where((a) => a.ownership.visibleIn(scope)).toList()
          ..sort((a, b) {
            if (a.isCard != b.isCard) return a.isCard ? 1 : -1;
            return b.balance.compareTo(a.balance);
          });

    final summary = summaryFor(scope);
    final visibleTxs = transactions.requireValue
        .where((t) => t.ownership.visibleIn(scope))
        .toList();
    // Lo fijo (pagos y cobros recurrentes) se cuenta aparte del gasto típico.
    final fixedKeys = {
      for (final c in detectRecurring(visibleTxs, now)) c.key,
      for (final c in allCommitments) recurringKey(c.title),
    };

    return HomeData(
      scope: scope,
      now: now,
      summary: summary,
      forecast: MonthForecast.compute(
        summary: summary,
        transactions: visibleTxs,
        fixedKeys: fixedKeys,
        now: now,
      ),
      byOwnership: {
        for (final o in Ownership.values)
          o: summaryFor(
            o == Ownership.personal ? Scope.personal : Scope.business,
          ).available,
      },
      accounts: visible,
      recent: transactions.requireValue
          .where((t) => t.ownership.visibleIn(scope))
          .take(HomeData.recentCount)
          .toList(),
      needsReconnect: visible
          .where((a) => a.status == ConnectionStatus.needsReconnect)
          .toList(),
      hasAnyAccount: allAccounts.isNotEmpty,
      business: business,
      stale: anyStale(sources),
      netWorthIncomplete: !investments.hasValue,
    );
  });
});
