import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Un plan con su avance: qué es, cuánto va, la barra y qué significa. Lo
/// usan los presupuestos y las metas, para que se lean igual.
class PlanRow extends StatelessWidget {
  const PlanRow({
    required this.leading,
    required this.title,
    required this.amount,
    required this.total,
    required this.meter,
    required this.note,
    required this.semanticLabel,
    required this.onTap,
    super.key,
    this.noteColor,
    this.business = false,
  });

  final Widget leading;
  final String title;

  /// "$85.400" y "de $100.000".
  final String amount;
  final String total;
  final Widget meter;

  /// Qué significa ese avance, en una frase.
  final String note;

  /// Solo para decir que algo va mal o quedó listo.
  final Color? noteColor;

  /// Es del negocio (solo se marca en la vista Todo).
  final bool business;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        child: ExcludeSemantics(
          child: Padding(
            padding: AppSpace.side.copyWith(
              top: AppSpace.sm,
              bottom: AppSpace.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leading,
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Si el nombre y las cifras no caben juntos, las cifras
                      // bajan enteras.
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpace.sm,
                        children: [
                          Text(
                            title,
                            style: AppTypography.strong.copyWith(color: c.ink),
                          ),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: AppSpace.xxs,
                            children: [
                              Text(
                                amount,
                                style: AppTypography.amount.copyWith(
                                  color: c.ink,
                                ),
                              ),
                              Text(
                                total,
                                style: AppTypography.small.copyWith(
                                  color: c.inkMuted,
                                  fontFeatures: AppTypography.tabular,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.xxs),
                      meter,
                      const SizedBox(height: AppSpace.xxs),
                      Text(
                        note,
                        style:
                            (noteColor == null
                                    ? AppTypography.small
                                    : AppTypography.label)
                                .copyWith(color: noteColor ?? c.inkMuted),
                      ),
                      if (business)
                        const Padding(
                          padding: EdgeInsets.only(top: AppSpace.xxs),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Tag('Negocio', tone: TagTone.business),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
