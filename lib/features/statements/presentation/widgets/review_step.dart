import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/statements/domain/statement_table.dart';
import 'package:inti/features/statements/presentation/line_selection.dart';
import 'package:inti/features/statements/presentation/widgets/statement_lines.dart';
import 'package:inti/features/transactions/domain/day_range.dart';
import 'package:inti/features/transactions/presentation/widgets/list_states.dart';

/// De qué lado quedó todo cuando el extracto solo trae de uno.
enum StatementSide {
  expenses('Gastos'),
  incomes('Ingresos');

  StatementSide(this.label);

  final String label;
}

/// Qué se leyó del extracto, antes de traer nada: cuántos son, cuánta plata
/// suman y cómo corregirlo si algo se leyó mal. Los repetidos vienen sin
/// marcar.
class ReviewStep extends StatelessWidget {
  const ReviewStep({
    required this.account,
    required this.reading,
    required this.lines,
    required this.now,
    required this.side,
    required this.asked,
    required this.reversed,
    required this.flipped,
    required this.busy,
    required this.comparing,
    required this.sent,
    required this.onSide,
    required this.onFlip,
    required this.onColumns,
    required this.onImport,
    required this.onOther,
    super.key,
  });

  final Account account;
  final StatementReading reading;
  final LineSelection lines;
  final DateTime now;

  /// Todos son gastos o todos son ingresos; `null` si no se sabe, o si hay de
  /// los dos.
  final StatementSide? side;

  /// Se intentó importar sin decir si son gastos o ingresos.
  final bool asked;

  /// Se leyó al revés de como viene, porque es de una tarjeta.
  final bool reversed;

  /// La persona cambió los signos.
  final bool flipped;
  final bool busy;

  /// Se está viendo cuáles ya estaban, y no guardando.
  final bool comparing;
  final int sent;

  final ValueChanged<StatementSide> onSide;
  final VoidCallback onFlip;

  /// `null` si el archivo no viene en columnas (un PDF).
  final VoidCallback? onColumns;
  final VoidCallback onImport;
  final VoidCallback onOther;

  String get _subtitle {
    final n = lines.candidates.length;
    final to = lines.candidates.first.line.date;
    final from = lines.candidates.last.line.date;
    final rate = Cop.format(account.rate.round());
    final tiny = reading.lines.length - n;
    return sentences([
      'De ${account.shortName}, del ${dayRange(from, to, now)}',
      switch (lines.duplicates) {
        0 => 'Ninguno estaba en Inti',
        1 when n == 1 => 'Ya estaba en Inti y viene sin marcar',
        1 => 'Uno ya estaba en Inti y viene sin marcar',
        final d when d == n => 'Todos estaban ya en Inti',
        final d => '$d ya estaban en Inti y vienen sin marcar',
      },
      if (tiny == 1)
        'Dejamos por fuera uno que no llega a un peso'
      else if (tiny > 1)
        'Dejamos por fuera $tiny que no llegan a un peso',
      if (account.isForeign)
        'Va en ${account.currency.label.toLowerCase()}, a $rate cada uno',
    ]);
  }

  /// Lo que conviene mirar antes de importar.
  List<Widget> get _notices => [
    if (reversed && !flipped && !reading.oneSided)
      const InlineNotice(
        icon: AppIcons.card,
        title: 'Leímos las compras como gastos',
        message:
            'En los extractos de tarjeta vienen en positivo. Si quedaron al '
            'revés, cambia los signos.',
      ),
    if (reading.missingYear)
      const InlineNotice(
        icon: AppIcons.calendar,
        title: 'El archivo no dice el año',
        message: 'Pusimos el más reciente. Mira que las fechas estén bien.',
      ),
    if (reading.unread > 0)
      InlineNotice(
        tone: MessageTone.warning,
        title: reading.unread == 1
            ? 'Un renglón no se entendió'
            : '${reading.unread} renglones no se entendieron',
        message: reading.unread == 1
            ? 'Quedó por fuera: «${reading.firstUnread}». Si hace falta, '
                  'anótalo a mano.'
            : 'Quedaron por fuera. El primero es «${reading.firstUnread}». Si '
                  'hacen falta, anótalos a mano.',
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final knows = side != null || !reading.oneSided;
    return AppPage(
      title: 'Encontramos ${movementsLabel(lines.candidates.length)}',
      subtitle: '$_subtitle.',
      modal: true,
      footer: ValueListenableBuilder(
        valueListenable: lines.tally,
        builder: (context, tally, _) => ActionBar(
          primary: AppButton(
            label: tally.count == 0 ? 'Importar' : 'Importar ${tally.count}',
            loading: busy,
            loadingLabel: comparing
                ? 'Comparando…'
                : 'Importando $sent de ${tally.count}…',
            onPressed: onImport,
          ),
        ),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: ValueListenableBuilder(
            valueListenable: lines.tally,
            builder: (context, tally, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpace.sm),
                SectionTitle(
                  '${tally.count} por traer',
                  action: tally.count > 0
                      ? 'Quitar todos'
                      : 'Marcar los nuevos',
                  onAction: busy
                      ? null
                      : tally.count > 0
                      ? lines.clear
                      : lines.markFresh,
                ),
                if (tally.count > 0)
                  _Sums(tally: tally, account: account, knows: knows),
              ],
            ),
          ),
        ),
        StatementLines(
          selection: lines,
          enabled: !busy,
          currency: account.currency,
          now: now,
          saysSide: knows,
        ),
        SliverToBoxAdapter(
          child: Column(
            children: [
              SectionNote(
                'El saldo de ${account.shortName} no cambia: el extracto '
                'cuenta lo que ya pasó.',
                padding: AppSpace.side.copyWith(top: AppSpace.md),
              ),
              AppButton.text(
                label: 'Elegir otro archivo',
                onPressed: busy ? null : onOther,
              ),
            ],
          ),
        ),
      ],
      children: [
        for (final notice in _notices)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.sm),
            child: notice,
          ),
        if (reading.oneSided)
          _SideQuestion(
            side: side,
            asked: asked,
            onSide: busy ? null : onSide,
            onColumns: busy ? null : onColumns,
          )
        else
          _Fixes(
            flipped: flipped,
            onFlip: busy ? null : onFlip,
            onColumns: busy ? null : onColumns,
          ),
      ],
    );
  }
}

/// Cuánto suma lo marcado: lo primero que se compara con el extracto. Se dice
/// solo cuando cambia, que es la respuesta a "Cambiar signos".
class _Sums extends StatelessWidget {
  const _Sums({
    required this.tally,
    required this.account,
    required this.knows,
  });

  final LineTally tally;
  final Account account;

  /// Se sabe qué salió y qué entró.
  final bool knows;

  @override
  Widget build(BuildContext context) {
    final a = account;
    String of(double v) =>
        a.isForeign ? foreignText(v, a.currency) : Cop.format(v.round());
    final LineTally(:out, :into) = tally;
    final text = !knows
        ? 'Suman ${of(out + into)}.'
        : out == 0
        ? 'Entraron ${of(into)}.'
        : into == 0
        ? 'Salieron ${of(out)}.'
        : 'Salieron ${of(out)} y entraron ${of(into)}.';
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: AppSpace.side.copyWith(bottom: AppSpace.xxs),
        child: Text(
          text,
          semanticsLabel: Cop.spokenIn(text),
          style: AppTypography.body.copyWith(color: context.colors.inkMuted),
        ),
      ),
    );
  }
}

/// "¿Son gastos o ingresos?", cuando el extracto trae todo de un solo lado.
class _SideQuestion extends StatelessWidget {
  const _SideQuestion({
    required this.side,
    required this.asked,
    required this.onSide,
    required this.onColumns,
  });

  final StatementSide? side;
  final bool asked;
  final ValueChanged<StatementSide>? onSide;
  final VoidCallback? onColumns;

  static const String _question = '¿Son gastos o ingresos?';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FieldLabel(_question),
      const SizedBox(height: AppSpace.xs),
      Padding(
        padding: AppSpace.side,
        child: AbsorbPointer(
          absorbing: onSide == null,
          child: Segmented<StatementSide?>(
            label: _question,
            options: [for (final s in StatementSide.values) Choice(s, s.label)],
            selected: side,
            onSelected: (s) => onSide?.call(s!),
          ),
        ),
      ),
      Padding(
        padding: AppSpace.side,
        child: FieldMessage(
          help: side == null
              ? 'El extracto no lo dice: todos vienen sin signo.'
              : null,
          error: side == null && asked
              ? 'Dinos si son gastos o ingresos para traerlos.'
              : null,
        ),
      ),
      if (onColumns != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpace.gutter - AppSpace.sm),
            child: AppButton.text(
              label: 'Elegir columnas',
              onPressed: onColumns,
            ),
          ),
        ),
    ],
  );
}

/// Lo que se puede corregir si algo se leyó mal.
class _Fixes extends StatelessWidget {
  const _Fixes({
    required this.flipped,
    required this.onFlip,
    required this.onColumns,
  });

  final bool flipped;
  final VoidCallback? onFlip;
  final VoidCallback? onColumns;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FieldLabel('¿Algo se leyó mal?'),
      Semantics(
        container: true,
        explicitChildNodes: true,
        label: '¿Algo se leyó mal?',
        child: Padding(
          padding: AppSpace.side,
          child: Wrap(
            spacing: AppSpace.xs,
            runSpacing: isLargeText(context) ? AppSpace.xs : 0,
            children: [
              AppChip(
                label: 'Cambiar signos',
                selected: flipped,
                semanticLabel: flipped
                    ? 'Cambiar signos. Los gastos y los ingresos van al revés '
                          'que en el archivo'
                    : 'Cambiar signos: los gastos pasan a ingresos y los '
                          'ingresos a gastos',
                onTap: onFlip == null
                    ? null
                    : () {
                        Haptics.select();
                        onFlip!();
                      },
              ),
              if (onColumns != null)
                AppChip(
                  label: 'Elegir columnas',
                  trailingIcon: AppIcons.next,
                  onTap: onColumns,
                ),
            ],
          ),
        ),
      ),
    ],
  );
}
