import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';

/// Una punta del recorrido de la plata.
@immutable
class RouteEnd {
  const RouteEnd({
    required this.label,
    required this.account,
    this.unknown = 'No sabemos cuál',
    this.note,
  });

  /// "Sale de", "Llega a".
  final String label;

  /// `null` si no se reconoce la cuenta: se dice [unknown].
  final Account? account;
  final String unknown;

  /// Cómo queda esa cuenta ("Te quedan $2.900.000").
  final String? note;
}

/// "Visa •• 4521" se oye "Visa terminada en 4521": los puntos no se entienden
/// al oírlos.
String sayEnding(String text) => text.replaceAll('••', 'terminada en');

/// Los puntos y la terminación de una cuenta van en el mismo renglón.
String keepEnding(String text) => text.replaceAll('•• ', '••\u00A0');

/// De dónde sale y a dónde llega la plata: dos cuentas unidas por una línea.
/// Los nombres siempre van completos: es lo que hay que comprobar.
class FromTo extends StatelessWidget {
  const FromTo({required this.from, required this.to, super.key});

  final RouteEnd from;
  final RouteEnd to;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side,
    child: Column(
      children: [
        _End(end: from, linked: true),
        _End(end: to),
      ],
    ),
  );
}

class _End extends StatelessWidget {
  const _End({required this.end, this.linked = false});

  final RouteEnd end;

  /// Baja la línea hasta la otra cuenta.
  final bool linked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = end.account;
    final name = a?.shortName ?? end.unknown;
    final note = end.note;
    return Semantics(
      container: true,
      label: [
        '${end.label} $name',
        ?a?.secondaryLine,
        if (note != null) Cop.spokenIn(note) ?? note,
      ].map(sayEnding).join('. '),
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              children: [
                if (a == null)
                  const LeadingIcon(AppIcons.wallet)
                else
                  AccountBadge(a),
                if (linked)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.xxs,
                      ),
                      child: SizedBox(
                        width: 2,
                        child: ColoredBox(color: c.lineStrong),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: linked ? AppSpace.lg : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      end.label,
                      style: AppTypography.small.copyWith(color: c.inkMuted),
                    ),
                    Text(
                      keepEnding(name),
                      style: AppTypography.heading.copyWith(color: c.ink),
                    ),
                    if (note != null)
                      Text(
                        note,
                        style: AppTypography.body.copyWith(
                          color: c.inkMuted,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
