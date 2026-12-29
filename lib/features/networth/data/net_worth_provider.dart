import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/networth/domain/net_worth.dart';
import 'package:inti/features/networth/domain/net_worth_history.dart';

/// Lo que compone el patrimonio (para reintentar si algo falla).
final List<ProviderBase<Object?>> netWorthSources = [
  accountsProvider,
  investmentsProvider,
];

/// Patrimonio de la vista activa.
///
/// Mientras las inversiones cargan se espera: si no, la cifra saltaría de
/// golpe. Si fallan, sale incompleto y marcado ([NetWorth.incomplete]), nunca
/// como si fuera el total.
final netWorthProvider = Provider<AsyncValue<NetWorth>>((ref) {
  final accounts = ref.watch(accountsProvider);
  final investments = ref.watch(investmentsProvider);
  final scope = ref.watch(scopeProvider);
  final failed = investments.hasError && !investments.hasValue;
  return combineAsync(
    [accounts, if (!failed) investments],
    () => NetWorth.of(
      accounts: accounts.requireValue,
      investments: investments.value,
      scope: scope,
    ),
  );
});

/// Historial de patrimonio por ámbito. Necesita todo lo que lo compone: una
/// historia sin las inversiones contaría otra cosa.
///
/// Con el servidor no hay: la de aquí es inventada, y nadie guarda todavía la
/// de verdad.
final netWorthHistoryProvider = Provider<AsyncValue<NetWorthHistory?>>((ref) {
  if (ref.watch(apiBaseUrlProvider) != null) return const AsyncData(null);
  final accounts = ref.watch(accountsProvider);
  final investments = ref.watch(investmentsProvider);
  final now = ref.watch(nowProvider);
  return combineAsync([accounts, investments], () {
    int today(Scope scope) => NetWorth.of(
      accounts: accounts.requireValue,
      investments: investments.requireValue,
      scope: scope,
    ).total;
    return buildDemoHistory(
      personalNow: today(Scope.personal),
      businessNow: today(Scope.business),
      now: now,
    );
  });
});
