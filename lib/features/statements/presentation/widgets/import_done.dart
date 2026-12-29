import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/statements/presentation/line_selection.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/widgets/list_states.dart';

/// Qué pasó con cada renglón del extracto.
@immutable
class ImportSummary {
  const ImportSummary({
    required this.imported,
    required this.alreadyThere,
    required this.leftOut,
    required this.toReview,
  });

  factory ImportSummary.of(LineSelection lines, List<Transaction> added) {
    var alreadyThere = 0;
    var leftOut = 0;
    for (final (i, c) in lines.candidates.indexed) {
      if (lines.at(i).value) continue;
      c.duplicate ? alreadyThere++ : leftOut++;
    }
    return ImportSummary(
      imported: added.length,
      alreadyThere: alreadyThere,
      leftOut: leftOut,
      toReview: added.where((t) => t.needsReview).length,
    );
  }

  final int imported;

  /// No se trajeron porque ya estaban.
  final int alreadyThere;

  /// Los quitó la persona.
  final int leftOut;

  /// Parecen traslados entre sus cuentas: no cuentan hasta que responda.
  final int toReview;

  /// Qué parte de lo que llegó suma ya en las cifras.
  String get counting => toReview == 0
      ? 'Ya cuentan en tus resúmenes.'
      : toReview == imported
      ? 'No cuentan en tus resúmenes hasta que los revises.'
      : toReview == 1
      ? 'Ya cuentan en tus resúmenes, menos uno por revisar.'
      : 'Ya cuentan en tus resúmenes, menos los $toReview por revisar.';
}

/// Cuántos trajimos, cuántos no y por qué, y qué sigue. Si algo quedó mal, se
/// deshace todo de una vez.
class ImportDone extends StatelessWidget {
  const ImportDone({
    required this.account,
    required this.summary,
    required this.undoing,
    required this.onSee,
    required this.onUndo,
    super.key,
  });

  final Account account;
  final ImportSummary summary;

  /// Se están quitando los que se trajeron.
  final bool undoing;
  final VoidCallback onSee;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = summary;
    return AppPage.sky(
      title: 'Importar extracto',
      modal: true,
      header: const SizedBox.shrink(),
      footer: ActionBar(
        primary: AppButton(
          label: 'Ver movimientos',
          onPressed: undoing ? null : onSee,
        ),
        secondary: AppButton.text(
          label: 'Listo',
          expand: true,
          onPressed: undoing ? null : () => context.finish(),
        ),
      ),
      children: [
        StateView(
          mood: StateMood.success,
          title: 'Trajimos ${movementsLabel(s.imported)}',
          message:
              'Quedaron en ${account.shortName}, cada uno con su categoría. '
              '${s.counting}',
        ),
        const SizedBox(height: AppSpace.md),
        if (s.alreadyThere + s.leftOut > 0)
          FactList(
            children: [
              if (s.alreadyThere > 0)
                FactRow('Saltamos, ya estaban', '${s.alreadyThere}'),
              if (s.leftOut > 0)
                FactRow('Saltamos, los quitaste', '${s.leftOut}'),
            ],
          ),
        if (s.toReview > 0)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: RowTile(
              leading: LeadingIcon(
                AppIcons.transfer,
                tint: Tint(c.transfer, c.transferSoft),
              ),
              title: s.toReview == 1
                  ? 'Uno parece un traslado'
                  : '${s.toReview} parecen traslados',
              subtitle: 'Dinos si esa plata pasó entre tus cuentas',
              onTap: undoing
                  ? null
                  : () => context.push(Routes.reviewTransfers),
            ),
          ),
        const SizedBox(height: AppSpace.sm),
        Center(
          child: MergeSemantics(
            child: Semantics(
              liveRegion: undoing,
              child: AppButton.text(
                label: undoing ? 'Quitándolos…' : 'Deshacer la importación',
                icon: AppIcons.undo,
                onPressed: undoing ? null : onUndo,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
