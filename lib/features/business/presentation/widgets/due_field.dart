import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Hasta cuándo se puede elegir una fecha de vencimiento.
const int _maxYears = 2;

/// Un plazo a un toque ("En 15 días") u otra fecha con el selector del
/// sistema. Debajo dice en qué día cae, para no tener que contar.
class DueField extends StatelessWidget {
  const DueField({
    required this.label,
    required this.days,
    required this.value,
    required this.today,
    required this.onChanged,
    super.key,
    this.verb = 'Vence el',
  });

  /// "¿Cuándo vence?".
  final String label;

  /// Plazos sugeridos, en días desde hoy.
  final List<int> days;
  final DateTime value;
  final DateTime today;
  final ValueChanged<DateTime> onChanged;

  /// Cómo empieza la frase con la fecha ("Vence el 8 de noviembre").
  final String verb;

  Future<void> _pickOther(BuildContext context) async {
    Haptics.select();
    final date = await pickDate(
      context,
      title: label,
      initial: value,
      first: dateOnly(today),
      last: DateTime(today.year + _maxYears, today.month, today.day),
    );
    if (date != null) onChanged(dateOnly(date));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final term = daysBetween(today, value);
    final other = !days.contains(term);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        const SizedBox(height: AppSpace.xxs),
        ChoiceChips<int>(
          label: label,
          options: [
            for (final d in days)
              Choice(d, d == 0 ? 'Hoy' : 'En $d ${d == 1 ? 'día' : 'días'}'),
          ],
          selected: other ? null : term,
          onSelected: (d) => onChanged(dateOnly(today).add(Duration(days: d))),
          trailing: AppChip(
            label: 'Otra fecha',
            icon: AppIcons.calendar,
            selected: other,
            exclusive: true,
            onTap: () => _pickOther(context),
          ),
        ),
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.xxs),
          child: Semantics(
            liveRegion: true,
            child: Text(
              '$verb ${Dates.dayMonth(value)}'
              '${value.year == today.year ? '' : ' de ${value.year}'}.',
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
          ),
        ),
      ],
    );
  }
}
