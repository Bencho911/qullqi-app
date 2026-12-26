import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/domain/terms.dart';

/// Hasta cuándo se puede elegir una fecha de vencimiento.
const int _maxYears = 2;

/// Hasta dónde se puede ir hacia atrás: lo que se guarda una factura para los
/// impuestos.
const int _pastYears = 5;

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
    this.from,
    this.verb = 'Vence el',
    this.pastVerb = 'Venció el',
  });

  /// "¿Cuándo vence?".
  final String label;

  /// Plazos sugeridos, en días desde [from].
  final List<int> days;
  final DateTime value;
  final DateTime today;
  final ValueChanged<DateTime> onChanged;

  /// Desde cuándo corre el plazo (el día en que se hizo la factura). Por
  /// defecto, hoy.
  final DateTime? from;

  /// Cómo empieza la frase con la fecha ("Vence el 8 de noviembre"), y si esa
  /// fecha ya pasó.
  final String verb;
  final String pastVerb;

  @override
  Widget build(BuildContext context) {
    final start = from ?? dateOnly(today);
    final fromToday = daysBetween(start, today) == 0;
    String name(int d) => switch ((d, fromToday)) {
      (0, true) => 'Hoy',
      (0, false) => 'El mismo día',
      (1, true) => 'En 1 día',
      (1, false) => 'Al otro día',
      (_, true) => 'En $d días',
      (_, false) => 'A los $d días',
    };
    return _DayChips(
      label: label,
      options: [for (final d in days) Choice(daysAfter(start, d), name(d))],
      value: value,
      first: start,
      last: DateTime(today.year + _maxYears, today.month, today.day),
      caption:
          '${daysBetween(today, value) < 0 ? pastVerb : verb} '
          '${Dates.day(value, today)}.',
      onChanged: onChanged,
    );
  }
}

/// El día en que pasó algo ("¿Cuándo la hiciste?"): casi siempre hoy o ayer, y
/// si no, uno hacia atrás.
class PastDayField extends StatelessWidget {
  const PastDayField({
    required this.label,
    required this.value,
    required this.today,
    required this.verb,
    required this.onChanged,
    super.key,
    this.note,
  });

  final String label;
  final DateTime value;
  final DateTime today;

  /// Cómo empieza la frase con la fecha ("La hiciste el").
  final String verb;
  final ValueChanged<DateTime> onChanged;

  /// Lo que cambia por ser ese día, después de la fecha.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final day = dateOnly(today);
    return _DayChips(
      label: label,
      options: [Choice(day, 'Hoy'), Choice(daysAfter(day, -1), 'Ayer')],
      value: value,
      first: DateTime(today.year - _pastYears, today.month, today.day),
      last: day,
      caption: sentences(['$verb ${Dates.day(value, today)}.', ?note]),
      onChanged: onChanged,
    );
  }
}

class _DayChips extends StatelessWidget {
  const _DayChips({
    required this.label,
    required this.options,
    required this.value,
    required this.first,
    required this.last,
    required this.caption,
    required this.onChanged,
  });

  final String label;
  final List<Choice<DateTime>> options;
  final DateTime value;

  /// Entre qué días deja elegir el calendario.
  final DateTime first;
  final DateTime last;
  final String caption;
  final ValueChanged<DateTime> onChanged;

  Future<void> _pickOther(BuildContext context) async {
    Haptics.select();
    final date = await pickDate(
      context,
      title: label,
      initial: value,
      first: first,
      last: last,
    );
    if (date != null) onChanged(dateOnly(date));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final other = !options.any((o) => o.value == value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        const SizedBox(height: AppSpace.xxs),
        ChoiceChips<DateTime>(
          label: label,
          options: options,
          selected: other ? null : value,
          onSelected: onChanged,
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
              caption,
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
          ),
        ),
      ],
    );
  }
}
