import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/institution_colors.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// Días antes del vencimiento en que se marca como urgente.
const int maturityUrgentDays = 7;

/// Círculo de una inversión: las iniciales de donde está o, si no está en
/// ningún banco, el dibujo de su tipo.
class InvestmentBadge extends StatelessWidget {
  const InvestmentBadge(
    this.investment, {
    super.key,
    this.size = AppSize.leading,
  });

  final Investment investment;
  final double size;

  @override
  Widget build(BuildContext context) {
    final i = investment;
    return i.institution == null
        ? LeadingIcon(i.kind.icon, size: size)
        : LeadingText(
            i.initials,
            tint: InstitutionColors.of(i.badge),
            size: size,
          );
  }
}

/// Una inversión en la lista: cuál es, cuánto vale hoy y cuánto ha ganado.
class InvestmentRow extends StatelessWidget {
  const InvestmentRow({
    required this.investment,
    required this.now,
    required this.showOwnership,
    required this.onTap,
    super.key,
  });

  final Investment investment;
  final DateTime now;

  /// Marca lo del negocio (solo en la vista Todo).
  final bool showOwnership;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final i = investment;
    final business = showOwnership && i.ownership == Ownership.business;
    final (subtitle, color) = _status(context);
    // Sin saber cuánto se puso no hay de qué sacar un porcentaje.
    final percent = i.invested <= 0
        ? null
        : Cop.percent(i.returnRatio.abs() * 100, decimals: 1);
    return RowTile(
      onTap: onTap,
      leading: InvestmentBadge(i),
      title: i.name,
      // Un nombre largo baja de línea; no se corta.
      titleMaxLines: 4,
      subtitle: subtitle,
      subtitleColor: color,
      tags: [if (business) const Tag('Negocio', tone: TagTone.business)],
      value: Column(
        crossAxisAlignment: isLargeText(context)
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          MoneyText(
            i.value,
            key: ValueKey(i.id),
            color: i.needsReconnect ? c.inkMuted : null,
          ),
          if (i.gain != 0)
            Text(
              // La cifra dice cuánto y el porcentaje deja comparar una con
              // otra.
              [
                Cop.format(i.gain, signed: true),
                if (percent != null) '($percent)',
              ].join(' '),
              style: AppTypography.small.copyWith(
                color: i.gain > 0 ? c.income : c.inkMuted,
                fontFeatures: AppTypography.tabular,
              ),
            ),
        ],
      ),
      semanticLabel: Cop.spokenRow([
        i.name,
        subtitle,
        'Vale ${Cop.spoken(i.value)}',
        [
          spokenGain(i.gain),
          if (i.gain != 0 && percent != null) 'el $percent',
        ].join(', '),
        if (business) 'Negocio',
      ]),
    );
  }

  (String, Color?) _status(BuildContext context) {
    final c = context.colors;
    final i = investment;
    if (i.needsReconnect) {
      return ('Venció el permiso. Valor ${dataAge(i.lastSync, now)}', c.danger);
    }
    final place = i.institution ?? i.kind.label;
    final days = i.daysToMaturity(now);
    if (days == null) return (place, null);
    final due = Dates.dueLabel(i.maturity!, now);
    return days <= maturityUrgentDays
        ? (due, days < 0 ? c.danger : c.warning)
        : ('$place, ${due.toLowerCase()}', null);
  }
}

/// [gainPhrase] para el lector de pantalla.
String spokenGain(int gain) {
  if (gain == 0) return 'Sin ganancia ni pérdida';
  return gain > 0
      ? 'Ganaste ${Cop.spoken(gain)}'
      : 'Perdiste ${Cop.spoken(-gain)}';
}

/// Lo que pusiste y lo que ganaste, como partes de lo que vale hoy. Si hay
/// pérdida, lo que queda y lo que se perdió, como partes de lo que pusiste.
class GainBar extends StatelessWidget {
  const GainBar({required this.invested, required this.value, super.key});

  final int invested;
  final int value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final gain = value - invested;
    final ratio = invested <= 0 ? 0.0 : gain.abs() / invested;
    final percent = Cop.percent(ratio * 100, decimals: 1);
    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.md),
      child: PartsBar(
        parts: gain < 0
            ? [
                Part('Te queda de lo que pusiste', value, c.ground),
                Part('Perdiste el $percent', -gain, c.deficit),
              ]
            : [
                Part('Pusiste', invested, c.ground),
                Part(
                  gain == 0 ? 'Ganaste' : 'Ganaste el $percent',
                  gain,
                  c.terraces.first,
                ),
              ],
      ),
    );
  }
}
