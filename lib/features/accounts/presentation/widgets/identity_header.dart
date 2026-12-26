import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Tamaño del círculo que va con [IdentityHeader].
const double identityBadgeSize = 48;

/// De qué trata un detalle, sobre el cielo: su círculo, su nombre y qué es.
/// Es el único título de la pantalla; al desplazar pasa a la barra.
class IdentityHeader extends StatelessWidget {
  const IdentityHeader({
    required this.badge,
    required this.title,
    super.key,
    this.subtitle,
    this.semanticLabel,
  });

  /// Círculo de [identityBadgeSize].
  final Widget badge;
  final String title;
  final String? subtitle;

  /// Lo que oye el lector en lugar de [title] y [subtitle].
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.xxs,
        AppSpace.gutter,
        AppSpace.md,
      ),
      child: Semantics(
        header: true,
        label: semanticLabel,
        excludeSemantics: semanticLabel != null,
        child: Row(
          children: [
            badge,
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TitleText(
                    title,
                    style: AppTypography.heading.copyWith(color: c.ink),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      semanticsLabel: Cop.spokenIn(subtitle!),
                      style: AppTypography.small.copyWith(color: c.onSkyMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
