import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/planning/data/savings.dart';
import 'package:inti/features/planning/presentation/planning_controller.dart';

/// El cálculo del disponible, paso a paso, y lo que no resta.
Future<void> explainAvailable(BuildContext context, MoneySummary summary) =>
    showAppSheet<void>(
      context,
      title: 'Cómo calculamos tu disponible',
      builder: (_) => _Explanation(summary),
    );

class _Explanation extends StatelessWidget {
  const _Explanation(this.summary);

  final MoneySummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
          child: Text(
            'Lo que tienes en tus cuentas menos lo que vence en los '
            'próximos 30 días: tarjetas, pagos fijos e impuestos. El cupo '
            'de tus tarjetas no cuenta: no es tu plata.',
            style: AppTypography.body.copyWith(color: context.colors.inkMuted),
          ),
        ),
        FactList(
          children: [
            FactRow.money('En tus cuentas', s.liquid),
            FactRow.money('Vence en 30 días', -s.committed),
            FactRow.money(
              'Disponible para gastar',
              s.available,
              emphasis: true,
            ),
          ],
        ),
        const _SetAside(),
      ],
    );
  }
}

/// Lo separado para metas sigue en las cuentas y por eso no se resta. Es fácil
/// gastarlo sin querer: aquí se dice cuánto es, o que no se pudo saber.
class _SetAside extends ConsumerWidget {
  const _SetAside();

  static const String _careful =
      'Esa plata sigue en tus cuentas y dentro del disponible. Tenla en cuenta '
      'antes de gastar.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(savingsProvider);
    final s = state.value;
    // Aún no se sabe, o se sabe que no hay nada separado.
    if (s == null ? !state.hasError : s.total == 0 && !s.sharedFailed) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm, bottom: AppSpace.md),
      child: s == null || s.total == 0
          ? InlineNotice(
              icon: AppIcons.offline,
              title: s == null
                  ? 'No pudimos cargar lo que separaste para tus metas'
                  : 'No pudimos cargar tus metas compartidas',
              message:
                  'Si separaste plata ahí, también está dentro del '
                  'disponible.',
              actionLabel: 'Reintentar',
              busyLabel: state.isLoading ? 'Cargando…' : null,
              onAction: () => retryAll(ref, goalSources),
            )
          : InlineNotice(
              icon: AppIcons.goal,
              title: 'Separaste ${Cop.format(s.total)} para tus metas',
              message: [
                if (s.shared > 0)
                  '${Cop.format(s.shared)} son de metas con otras personas.',
                if (s.sharedFailed)
                  'No cuenta tus metas compartidas: no pudimos cargarlas.',
                _careful,
              ].join(' '),
              actionLabel: 'Ver metas',
              onAction: () {
                Navigator.of(context).pop();
                context.go(Routes.goals);
              },
            ),
    );
  }
}
