import 'dart:math' as math;

import 'package:flutter/material.dart';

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
            caption: '${s.start == s.end ? 'El' : 'Del'} ${s.range}.',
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

/// La cabecera mientras carga: mismas medidas, sin cifras.
class SummaryHeaderLoading extends StatelessWidget {
  const SummaryHeaderLoading({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(
      AppSpace.gutter,
      AppSpace.xs,
      AppSpace.gutter,
      AppSpace.lg,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Skeleton(width: 240, height: 32, onSky: true),
        SizedBox(height: AppSpace.lg),
        Skeleton(width: 140, height: 18, onSky: true),
        SizedBox(height: AppSpace.sm),
        Skeleton(width: 248, height: 44, onSky: true),
        SizedBox(height: AppSpace.lg),
        Skeleton(height: 10, onSky: true),
        SizedBox(height: AppSpace.xl),
        Skeleton(height: 10, onSky: true),
      ],
    ),
  );
}
