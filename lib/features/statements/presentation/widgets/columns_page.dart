import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/statements/domain/statement_table.dart';
import 'package:inti/features/statements/presentation/widgets/statement_lines.dart';
import 'package:inti/features/transactions/domain/foreign_money.dart';

/// Qué trae cada columna del archivo, con los primeros renglones a la vista
/// para comprobarlo. Sirve para cualquier banco, aunque no conozcamos su
/// formato.
class ColumnsPage extends StatefulWidget {
  const ColumnsPage({
    required this.reading,
    required this.currency,
    required this.onUse,
    super.key,
    this.onOther,
  });

  /// Lo que se entendió hasta ahora: de ahí parte.
  final StatementReading reading;

  /// La de la cuenta: los montos del archivo van en ella.
  final Currency currency;

  /// Recibe el archivo leído con las columnas nuevas.
  final ValueChanged<StatementReading> onUse;

  /// Elegir otro archivo. Con esto es un paso de la importación; sin esto se
  /// abrió encima de la revisión, y volver la deja como estaba.
  final VoidCallback? onOther;

  @override
  State<ColumnsPage> createState() => _ColumnsPageState();
}

class _ColumnsPageState extends State<ColumnsPage> {
  late StatementColumns _columns = widget.reading.columns;

  /// Lo que salió y lo que entró van en columnas distintas.
  late bool _apart = _columns.amount == null && _columns.complete;
  bool _tried = false;

  StatementTable get _table => widget.reading.table!;

  /// Solo las que valen según cómo venga el valor.
  StatementColumns get _chosen => _apart
      ? _columns.copyWith(amount: () => null, side: () => null)
      : _columns.copyWith(out: () => null, into: () => null);

  /// Una columna sirve para una sola cosa: si ya estaba en otra, se la quita.
  StatementColumns _without(int? i) {
    int? keep(int? own) => own == i ? null : own;
    return StatementColumns(
      date: keep(_columns.date),
      description: keep(_columns.description),
      amount: keep(_columns.amount),
      out: keep(_columns.out),
      into: keep(_columns.into),
      side: keep(_columns.side),
    );
  }

  Future<void> _pick(
    String title,
    int? selected,
    StatementColumns Function(StatementColumns free, int? i) use, {
    String? none,
  }) async {
    final picked = await pickFromSheet<int>(
      context,
      title: title,
      selected: selected ?? (none == null ? null : -1),
      options: [
        if (none != null) PickOption(value: -1, title: none),
        for (final (i, name) in _table.names.indexed)
          PickOption(value: i, title: name, subtitle: _examples(i)),
      ],
    );
    if (picked == null || !mounted) return;
    final i = picked < 0 ? null : picked;
    setState(() => _columns = use(i == null ? _columns : _without(i), i));
  }

  String _examples(int i) {
    final examples = _table.examples(i);
    return examples.isEmpty ? 'Está vacía' : 'Ej. ${examples.join(', ')}';
  }

  /// El campo de un dato, con la columna que lo trae.
  Widget _field({
    required String label,
    required int? column,
    required VoidCallback onTap,
    IconData icon = AppIcons.table,
    String empty = 'Elige la columna',
    String? error,
  }) => PickField(
    label: label,
    leading: LeadingIcon(icon),
    value: column == null ? empty : _table.names[column],
    // Con letra grande el ejemplo no cabe entero; abajo se ve cómo queda.
    detail: column == null || isLargeText(context)
        ? null
        : _table.examples(column).firstOrNull,
    placeholder: column == null,
    semanticValue: column == null
        ? 'Sin elegir'
        : '${_table.names[column]}. ${_examples(column)}',
    error: error,
    onTap: onTap,
  );

  void _use(StatementReading preview) {
    if (preview.lines.isEmpty) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    Haptics.commit();
    // La persona ya dijo cuáles son: no hay más que preguntar.
    widget.onUse(_table.read(_chosen));
  }

  @override
  Widget build(BuildContext context) {
    final c = _chosen;
    final step = widget.onOther != null;
    final preview = _table.read(c, limit: _shown);
    final missing = _tried ? 'Elige la columna para seguir.' : null;
    final paid = c.amount != null || c.out != null || c.into != null;
    return AppPage(
      title: 'Elegir columnas',
      subtitle: step
          ? 'No supimos qué trae cada una. Dinos dónde va cada dato.'
          : 'Dinos qué trae cada columna de tu archivo.',
      modal: step,
      footer: ActionBar(
        primary: AppButton(
          label: 'Usar estas columnas',
          onPressed: () => _use(preview),
        ),
        secondary: !step
            ? null
            : AppButton.text(
                label: 'Elegir otro archivo',
                expand: true,
                onPressed: widget.onOther,
              ),
      ),
      children: [
        RowGroup(
          children: [
            _field(
              label: 'Fecha',
              icon: AppIcons.calendar,
              column: c.date,
              error: c.date == null ? missing : null,
              onTap: () => _pick(
                '¿Dónde está la fecha?',
                c.date,
                (free, i) => free.copyWith(date: () => i),
              ),
            ),
            _field(
              label: 'Descripción',
              icon: AppIcons.note,
              column: c.description,
              empty: 'Ninguna',
              onTap: () => _pick(
                '¿Dónde dice qué fue?',
                c.description,
                (free, i) => free.copyWith(description: () => i),
                none: 'Ninguna',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        const FieldLabel('¿Cómo viene el valor?'),
        const SizedBox(height: AppSpace.xs),
        Padding(
          padding: AppSpace.side,
          child: Segmented<bool>(
            label: '¿Cómo viene el valor?',
            options: const [
              Choice(false, 'En una columna'),
              Choice(true, 'En dos columnas'),
            ],
            selected: _apart,
            onSelected: (v) => setState(() => _apart = v),
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        RowGroup(
          children: _apart
              ? [
                  _field(
                    label: 'Lo que salió',
                    icon: AppIcons.expense,
                    column: c.out,
                    error: paid ? null : missing,
                    onTap: () => _pick(
                      '¿Dónde está lo que salió?',
                      c.out,
                      (free, i) => free.copyWith(out: () => i),
                    ),
                  ),
                  _field(
                    label: 'Lo que entró',
                    icon: AppIcons.income,
                    column: c.into,
                    onTap: () => _pick(
                      '¿Dónde está lo que entró?',
                      c.into,
                      (free, i) => free.copyWith(into: () => i),
                    ),
                  ),
                ]
              : [
                  _field(
                    label: 'Valor',
                    icon: AppIcons.cash,
                    column: c.amount,
                    error: paid ? null : missing,
                    onTap: () => _pick(
                      '¿Dónde está el valor?',
                      c.amount,
                      (free, i) => free.copyWith(amount: () => i),
                    ),
                  ),
                  _field(
                    label: 'Dice si salió o entró',
                    icon: AppIcons.transfer,
                    column: c.side,
                    empty: 'Ninguna, lo dice el signo',
                    onTap: () => _pick(
                      '¿Dónde dice si salió o entró?',
                      c.side,
                      (free, i) => free.copyWith(side: () => i),
                      none: 'Ninguna, lo dice el signo',
                    ),
                  ),
                ],
        ),
        _Preview(preview: preview, currency: widget.currency, tried: _tried),
      ],
    );
  }

  /// Con tres renglones ya se ve si calza.
  static const int _shown = 3;
}

/// Los primeros movimientos, como quedarían.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.preview,
    required this.currency,
    required this.tried,
  });

  final StatementReading preview;
  final Currency currency;
  final bool tried;

  @override
  Widget build(BuildContext context) {
    final lines = preview.lines;
    final complete = preview.columns.complete;
    return Section(
      title: 'Así quedan los primeros',
      children: [
        if (lines.isEmpty)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: AppSpace.side,
              child: FieldMessage(
                help: complete
                    ? 'Con esas columnas no sale ningún movimiento.'
                    : 'Elige la fecha y el valor para verlos.',
                error: complete && tried
                    ? 'Con esas columnas no sale ningún movimiento.'
                    : null,
              ),
            ),
          )
        else
          RowGroup(
            withLeading: false,
            children: [
              // Al cambiar una columna, el lector dice cómo quedó el primero.
              for (final (i, l) in lines.indexed)
                MergeSemantics(
                  child: Semantics(
                    liveRegion: i == 0,
                    child: RowTile(
                      title: l.description,
                      subtitle: Dates.day(l.date, preview.table!.now),
                      value: Text(
                        lineAmount(l, currency),
                        semanticsLabel: foreignSpoken(l.exact, currency),
                        style: AppTypography.amount.copyWith(
                          color: context.colors.ink,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
