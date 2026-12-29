import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// Los plazos más comunes de un CDT, en meses.
const List<int> _terms = [1, 3, 6, 12];

/// Hasta dónde se puede escoger: ningún CDT dura más.
const int _maxYears = 10;

/// Elige en el calendario el día en que vence un CDT.
Future<DateTime?> pickMaturity(
  BuildContext context, {
  required DateTime now,
  required DateTime first,
  DateTime? initial,
}) async {
  final picked = await pickDate(
    context,
    title: '¿Cuándo vence?',
    initial: initial ?? inMonths(dateOnly(now), 3),
    first: dateOnly(first),
    last: DateTime(now.year + _maxYears, now.month, now.day),
  );
  return picked == null ? null : dateOnly(picked);
}

/// Cuándo vence un CDT: un plazo común o el día exacto que dice el banco. Uno
/// que ya se tiene casi nunca vence a un número redondo de meses de hoy, y con
/// otra fecha el aviso llegaría el día que no es.
class MaturityField extends StatelessWidget {
  const MaturityField({
    required this.value,
    required this.now,
    required this.onChanged,
    super.key,
    this.label = '¿Cuándo vence?',
    this.from,
    this.canSkip = true,
    this.error,
  });

  final String label;

  /// El día elegido; `null` si no se sabe.
  final DateTime? value;
  final DateTime now;
  final ValueChanged<DateTime?> onChanged;

  /// Desde cuándo corre el plazo: el día en que se acabó el anterior. Por
  /// defecto, hoy.
  final DateTime? from;

  /// Se puede responder "No sé".
  final bool canSkip;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(now);
    final start = from ?? today;
    // Un plazo que ya pasó no dice cuándo vence ahora.
    final terms = [
      for (final m in _terms)
        if (inMonths(start, m) case final day when day.isAfter(today)) (m, day),
    ];
    final day = value;
    final other = day != null && !terms.any((t) => t.$2 == day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        ChoiceChips<DateTime?>(
          label: label,
          options: [
            if (canSkip) const Choice(null, 'No sé'),
            for (final (m, day) in terms)
              Choice(
                day,
                from == null ? 'En ${Dates.span(m)}' : '${Dates.span(m)} más',
              ),
          ],
          // Sin "No sé" y sin fecha no hay ninguna elegida.
          selected: day ?? (canSkip ? null : start),
          onSelected: onChanged,
          trailing: AppChip(
            label: other ? Dates.day(day, now) : 'Otra fecha',
            icon: AppIcons.calendar,
            selected: other,
            exclusive: true,
            semanticLabel: other ? '${Dates.day(day, now)}. Cambiar' : null,
            onTap: () async {
              final picked = await pickMaturity(
                context,
                now: now,
                first: today,
                initial: day,
              );
              if (picked == null) return;
              Haptics.select();
              onChanged(picked);
            },
          ),
        ),
        Padding(
          padding: AppSpace.side,
          child: FieldMessage(
            error: error,
            // Con "Otra fecha" el chip ya la dice.
            help: day == null || other
                ? null
                : 'Vence el ${Dates.day(day, now)}.',
          ),
        ),
      ],
    );
  }
}
