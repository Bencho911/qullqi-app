import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/presentation/line_selection.dart';

/// Los renglones del extracto. Un año puede traer cientos: solo se construyen
/// los que se ven.
class StatementLines extends StatelessWidget {
  const StatementLines({
    required this.selection,
    required this.enabled,
    super.key,
  });

  final LineSelection selection;

  /// `false` mientras se guardan.
  final bool enabled;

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
    required this.onTap,
  });

  final ImportCandidate candidate;
  final bool selected;
  final VoidCallback? onTap;

  /// Lo que se ve de la casilla: queda en el margen, como el resto.
  static const double _box = 18;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = candidate.line;
    final match = candidate.match;
    final income = l.amount > 0;
    final date = Dates.dayMonth(l.date);
    final why = match == null ? null : 'Ya lo tienes: ${match.title}';
    return Semantics(
      container: true,
      checked: selected,
      enabled: onTap != null,
      label: [
        l.description,
        if (income) 'Ingreso' else 'Gasto',
        Cop.spoken(l.amount.abs()),
        date,
        ?why,
      ].join('. '),
      onTap: onTap,
      excludeSemantics: true,
      child: RowTile(
        leading: SizedBox(
          width: _box,
          height: AppSize.leading,
          child: OverflowBox(
            maxWidth: AppSize.touch,
            maxHeight: AppSize.touch,
            // La fila entera se toca; la casilla solo muestra el estado.
            child: IgnorePointer(
              child: Checkbox(value: selected, onChanged: (_) {}),
            ),
          ),
        ),
        title: l.description,
        // El texto del banco es lo único que dice qué es: va casi completo.
        titleMaxLines: 3,
        subtitle: date,
        tags: [if (why != null) Tag(why)],
        value: Text(
          Cop.format(l.amount, signed: income),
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
    );
  }
}
