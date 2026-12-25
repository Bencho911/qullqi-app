import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// "¿Cuándo fue?": hoy, ayer u otra fecha. Casi siempre es hoy, y eso no pide
/// ningún toque.
class DayField extends StatelessWidget {
  const DayField({
    required this.value,
    required this.now,
    required this.onChanged,
    super.key,
  });

  /// Día elegido; `null` es hoy.
  final DateTime? value;
  final DateTime now;
  final ValueChanged<DateTime?> onChanged;

  Future<void> _pickOther(BuildContext context) async {
    final today = dateOnly(now);
    final picked = await pickDate(
      context,
      title: '¿Cuándo fue?',
      initial: value ?? today,
      first: DateTime(now.year - 5),
      last: today,
    );
    if (picked == null) return;
    final day = dateOnly(picked);
    onChanged(day == today ? null : day);
  }

  @override
  Widget build(BuildContext context) {
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final day = value;
    final other = day != null && day != yesterday;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '¿Cuándo fue?',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: AppSpace.side,
        child: Row(
          spacing: AppSpace.xs,
          children: [
            // En la misma línea: así alcanza a verse que abajo hay más.
            ExcludeSemantics(
              child: Text(
                'Cuándo',
                style: AppTypography.label.copyWith(
                  color: context.colors.inkMuted,
                ),
              ),
            ),
            const SizedBox.shrink(),
            for (final (label, d) in [('Hoy', null), ('Ayer', yesterday)])
              AppChip(
                label: label,
                selected: day == d,
                exclusive: true,
                onTap: () {
                  if (day == d) return;
                  Haptics.select();
                  onChanged(d);
                },
              ),
            AppChip(
              label: other ? Dates.dayMonth(day) : 'Otra fecha',
              icon: AppIcons.calendar,
              selected: other,
              exclusive: true,
              semanticLabel: other
                  ? '${Dates.dayMonth(day)}. Cambiar'
                  : 'Otra fecha',
              onTap: () => _pickOther(context),
            ),
          ],
        ),
      ),
    );
  }
}
