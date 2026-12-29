import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/reports/domain/summaries.dart';

/// Con cuánto se quedó la persona, y las dos barras que lo explican.
class SummaryBalance extends StatelessWidget {
  const SummaryBalance({required this.summary, required this.scope, super.key});

  final PeriodSummary summary;
  final Scope scope;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final most = math.max(1, math.max(s.income, s.expense));
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xs, bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Figure(
            // Otro periodo u otra vista es otra cifra: no cuenta desde la
            // anterior.
            key: ValueKey((s.title, scope)),
            label: switch ((s.saved >= 0, s.ongoing)) {
              (true, true) => 'Te va quedando',
              (true, false) => 'Te quedaste con',
              (false, true) => 'Vas gastando más de lo que entra',
              (false, false) => 'Gastaste más de lo que entró',
            },
            value: s.saved.abs(),
            // Sale más de lo que entra: no puede verse igual que tener plata.
            short: s.saved < 0,
            caption: sentences([
              '${s.start == s.end ? 'El' : 'Del'} ${s.range}.',
              if (s.toReview > 0) 'Sin contar ${s.toReview} por revisar.',
            ]),
          ),
          const SizedBox(height: AppSpace.md),
          _Flow(
            label: 'Entró',
            amount: s.income,
            share: s.income / most,
            tone: MeterTone.done,
          ),
          const SizedBox(height: AppSpace.sm),
          _Flow(label: 'Salió', amount: s.expense, share: s.expense / most),
        ],
      ),
    );
  }
}

/// Lo que entró o lo que salió, a la misma escala.
class _Flow extends StatelessWidget {
  const _Flow({
    required this.label,
    required this.amount,
    required this.share,
    this.tone = MeterTone.normal,
  });

  final String label;
  final int amount;
  final double share;
  final MeterTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: '$label ${Cop.spoken(amount)}',
      excludeSemantics: true,
      child: Padding(
        padding: AppSpace.side,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpace.sm,
              children: [
                Text(label, style: AppTypography.body.copyWith(color: c.ink)),
                Text(
                  Cop.format(amount),
                  style: AppTypography.amount.copyWith(color: c.ink),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.xxs),
            Meter(value: share, tone: tone, onSky: true, semanticLabel: label),
          ],
        ),
      ),
    );
  }
}

/// La cabecera mientras carga: las medidas de los periodos y de
/// [SummaryBalance], sin cifras.
class SummaryHeaderLoading extends StatelessWidget {
  const SummaryHeaderLoading({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: AppSpace.side,
        child: SizedBox(
          height: AppSize.touch,
          child: Row(
            spacing: AppSpace.xs,
            children: [
              Skeleton(width: 112, height: AppSize.chip, onSky: true),
              Skeleton(width: 80, height: AppSize.chip, onSky: true),
              // En una pantalla angosta, lo que quepa.
              Flexible(
                child: Skeleton(width: 104, height: AppSize.chip, onSky: true),
              ),
            ],
          ),
        ),
      ),
      SizedBox(height: AppSpace.xs),
      SkySkeleton(),
      Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.gutter,
          0,
          AppSpace.gutter,
          AppSpace.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpace.sm,
          children: [_FlowLoading(), _FlowLoading()],
        ),
      ),
    ],
  );
}

class _FlowLoading extends StatelessWidget {
  const _FlowLoading();

  @override
  Widget build(BuildContext context) {
    const style = AppTypography.body;
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: line * style.height!,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Skeleton(width: 64, height: line * 0.8, onSky: true),
          ),
        ),
        const SizedBox(height: AppSpace.xxs),
        const Skeleton(height: 10, onSky: true),
      ],
    );
  }
}
