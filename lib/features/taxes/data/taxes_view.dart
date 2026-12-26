import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Las cifras de impuestos.
///
/// La renta y el 4x1000 son de la persona, no de una vista: siempre suman toda
/// la plata, la personal y la del negocio.
@immutable
class TaxesView {
  const TaxesView({
    required this.gmf,
    required this.year,
    this.iva = const [],
    this.hiddenInGmf = false,
    this.hiddenInYear = false,
  });

  final GmfEstimate gmf;
  final YearSummary year;

  /// Esa cifra trae plata de un negocio que la persona tiene oculto. Hay que
  /// decirlo: en el resto de la app no la ve y las cuentas no le cuadrarían.
  final bool hiddenInGmf;
  final bool hiddenInYear;

  /// El de cada bimestre abierto, el que se paga primero adelante. Vacío si la
  /// persona no tiene negocio.
  final List<IvaEstimate> iva;
}

/// Lo que necesitan las cifras (para reintentar si algo falla). Sin negocio no
/// hay facturas que mirar.
List<ProviderBase<Object?>> taxSources({required bool hasBusiness}) => [
  transactionsProvider,
  accountsProvider,
  if (hasBusiness) invoicesProvider,
];

final taxesViewProvider = Provider<AsyncValue<TaxesView>>((ref) {
  final txs = ref.watch(transactionsProvider);
  final accounts = ref.watch(accountsProvider);
  final now = ref.watch(nowProvider);
  final hasBusiness = ref.watch(currentUserProvider).hasBusiness;
  final invoices = hasBusiness ? ref.watch(invoicesProvider) : null;
  return combineAsync([txs, accounts, ?invoices], () {
    final all = txs.requireValue;
    final debit = {
      for (final a in accounts.requireValue)
        if (!a.isCard) a.id,
    };
    GmfEstimate gmf(Scope scope) =>
        GmfEstimate.of(all, debitAccountIds: debit, scope: scope, now: now);
    YearSummary year(Scope scope) =>
        YearSummary.of(all, scope: scope, now: now);
    final total = gmf(Scope.all);
    final thisYear = year(Scope.all);
    final personal = year(Scope.personal);
    return TaxesView(
      gmf: total,
      year: thisYear,
      hiddenInGmf: !hasBusiness && total.base != gmf(Scope.personal).base,
      hiddenInYear:
          !hasBusiness &&
          (thisYear.income != personal.income ||
              thisYear.health != personal.health),
      iva: invoices == null
          ? const []
          : openIva(
              invoices.requireValue,
              all,
              now,
              paid: ref.watch(ivaPaidProvider),
            ),
    );
  });
});
