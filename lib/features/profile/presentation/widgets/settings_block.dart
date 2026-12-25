import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Bloque de ajustes sobre el fondo agrupado: su nombre, las filas en una
/// franja de lado a lado y, si hace falta, una aclaración debajo.
class SettingsBlock extends StatelessWidget {
  const SettingsBlock({
    required this.children,
    super.key,
    this.title,
    this.note,
    this.withLeading = true,
  });

  final String? title;
  final List<Widget> children;
  final String? note;

  /// `false` cuando las filas no llevan ícono al inicio.
  final bool withLeading;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title == null)
          const SizedBox(height: AppSpace.lg)
        else
          Padding(
            padding: AppSpace.side.copyWith(
              top: AppSpace.xl,
              bottom: AppSpace.xs,
            ),
            child: Semantics(
              header: true,
              child: Text(
                title!,
                style: AppTypography.heading.copyWith(color: c.ink),
              ),
            ),
          ),
        BleedBox(
          color: c.page,
          child: Material(
            type: MaterialType.transparency,
            child: RowGroup(withLeading: withLeading, children: children),
          ),
        ),
        if (note != null)
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xs),
            child: Text(
              note!,
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
          ),
      ],
    );
  }
}
