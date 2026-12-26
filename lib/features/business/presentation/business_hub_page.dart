import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/presentation/invoices_page.dart';
import 'package:inti/features/business/presentation/widgets/business_summary.dart';
import 'package:inti/features/business/presentation/widgets/figure_skeleton.dart';
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

final List<ProviderBase<Object?>> _sources = [
  invoicesProvider,
  billsProvider,
  transactionsProvider,
];

/// Tu negocio en una pantalla: lo que te deben, lo que debes y todas las
/// herramientas. Es lo mismo que muestra el Inicio en Negocio, con su propia
/// dirección.
class BusinessHubPage extends ConsumerWidget {
  const BusinessHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final invoices = ref.watch(invoicesProvider);
    final txs = ref.watch(transactionsProvider);
    final bills = ref.watch(billsProvider);
    // Ninguna cifra sale hasta tenerlas todas: "nada pendiente" mientras carga
    // sería mentira.
    final month = combineAsync(
      [invoices, txs, bills],
      () => BusinessMonth.of(
        invoices.requireValue,
        txs.requireValue,
        now,
        paid: ref.watch(ivaPaidProvider),
      ),
    );
    void retry() => retryAll(ref, _sources);
    return AppPage.sky(
      title: 'Tu negocio',
      header: switch (month) {
        AsyncValue(:final value?) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.lg),
          child: Figure(
            label: 'Te deben',
            value: value.receivable,
            caption: owedCaption([
              for (final i in invoices.requireValue)
                if (i.paidOn == null) i,
            ], now),
          ),
        ),
        AsyncError() => const SizedBox.shrink(),
        _ => const FigureSkeleton(),
      },
      children: [
        AsyncView(
          value: month,
          what: 'las cuentas del negocio',
          onRetry: retry,
          loading: const Padding(
            padding: EdgeInsets.only(top: AppSpace.xs),
            child: SkeletonRows(),
          ),
          builder: (month) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StaleNotice(
                sources: [invoices, txs, bills],
                what: 'las cuentas del negocio',
                onRetry: retry,
              ),
              const SizedBox(height: AppSpace.xs),
              BusinessFigures(month: month, now: now, showReceivable: false),
            ],
          ),
        ),
        // Abrir una herramienta no depende de las cifras.
        const BusinessTools(),
      ],
    );
  }
}
