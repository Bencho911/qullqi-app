import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/presentation/line_selection.dart';
import 'package:inti/features/transactions/domain/foreign_money.dart';

/// Los renglones del extracto. Un año puede traer cientos: solo se construyen
/// los que se ven.
class StatementLines extends StatelessWidget {
  const StatementLines({
    required this.selection,
    required this.enabled,
    required this.currency,
    required this.now,
    super.key,
    this.saysSide = true,
  });

  final LineSelection selection;

  /// `false` mientras se guardan.
  final bool enabled;

  /// La de la cuenta: así están escritos en el extracto.
  final Currency currency;
  final DateTime now;

  /// `false` mientras no se sepa si son gastos o ingresos: van sin signo.
  final bool saysSide;

  @override
  Widget build(BuildContext context) => SliverList.separated(
    itemCount: selection.candidates.length,
    separatorBuilder: (_, _) => const Divider(
      indent: AppSpace.gutter + _LineRow._box + AppSpace.sm,
      endIndent: AppSpace.gutter,
    ),
    itemBuilder: (context, i) => ValueListenableBuilder(
      valueListenable: selection.at(i),
      builder: (context, on, _) => _LineRow(
        candidate: selection.candidates[i],
        selected: on,
        currency: currency,
        now: now,
        saysSide: saysSide,
        onTap: !enabled
            ? null
            : () {
                Haptics.select();
                selection.toggle(i);
              },
      ),
    ),
  );
}

/// Un renglón con su casilla. Si ya estaba, dice con cuál coincide.
class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.candidate,
    required this.selected,
    required this.currency,
    required this.now,
    required this.saysSide,
    required this.onTap,
  });

  final ImportCandidate candidate;
  final bool selected;
  final Currency currency;
  final DateTime now;
  final bool saysSide;
  final VoidCallback? onTap;

  /// Lo que se ve de la casilla: queda en el margen, como el resto.
  static const double _box = 18;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = candidate.line;
    final match = candidate.match;
    final income = saysSide && l.amount > 0;
    final date = Dates.day(l.date, now);
    final why = match == null ? null : 'Ya lo tienes: ${match.title}';
    // Un solo nodo: la fila se toca y se alcanza con el teclado, y dice si está
    // marcada.
    return MergeSemantics(
      child: Semantics(
        checked: selected,
        child: RowTile(
          semanticLabel: Cop.spokenRow([
            l.description,
            if (income) 'Ingreso' else if (saysSide) 'Gasto',
            if (currency.isHome)
              Cop.spoken(l.amount.abs())
            else
              foreignSpoken(l.exact.abs(), currency),
            date,
            ?why,
          ]),
          leading: SizedBox(
            width: _box,
            height: AppSize.leading,
            child: OverflowBox(
              maxWidth: AppSize.touch,
              maxHeight: AppSize.touch,
              // La fila entera se toca; la casilla solo muestra el estado.
              child: IgnorePointer(child: CheckMark(value: selected)),
            ),
          ),
          title: l.description,
          // El texto del banco es lo único que dice qué es: va casi completo.
          titleMaxLines: 3,
          subtitle: date,
          tags: [if (why != null) Tag(why)],
          value: Text(
            lineAmount(l, currency, saysSide: saysSide),
            style: AppTypography.amount.copyWith(
              color: !selected
                  ? c.inkMuted
                  : income
                  ? c.income
                  : c.ink,
            ),
          ),
          showChevron: false,
          onTap: onTap,
        ),
      ),
    );
  }
}

/// El valor de un renglón en la moneda de la cuenta; sin signo si todavía no se
/// sabe si salió o entró.
String lineAmount(StatementLine l, Currency currency, {bool saysSide = true}) {
  if (currency.isHome) {
    return saysSide
        ? Cop.format(l.amount, signed: true)
        : Cop.format(l.amount.abs());
  }
  return saysSide
      ? foreignText(l.exact, currency, signed: true)
      : foreignText(l.exact.abs(), currency);
}
