import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// La cifra de una sección, con el aire que la separa del contenido.
class PlanHeader extends StatelessWidget {
  const PlanHeader({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: child,
  );
}

/// La cabecera mientras carga: mismas medidas, sin cifras.
class PlanHeaderSkeleton extends StatelessWidget {
  const PlanHeaderSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const PlanHeader(
    child: Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: AppSpace.xs),
          Skeleton(width: 212, height: 18, onSky: true),
          SizedBox(height: AppSpace.sm),
          Skeleton(width: 248, height: 44, onSky: true),
          SizedBox(height: AppSpace.sm),
          Skeleton(width: 284, onSky: true),
        ],
      ),
    ),
  );
}

/// Las filas mientras cargan.
class PlanRowsSkeleton extends StatelessWidget {
  const PlanRowsSkeleton(this.what, {super.key});

  /// "tus pagos".
  final String what;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Cargando $what',
    liveRegion: true,
    child: const Padding(
      padding: EdgeInsets.only(top: AppSpace.lg),
      child: SkeletonRows(count: 5),
    ),
  );
}

/// La última actualización falló: se ve lo anterior.
class StaleNotice extends StatelessWidget {
  const StaleNotice({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: AppSpace.md),
    child: InlineNotice(
      icon: AppIcons.offline,
      title: 'No pudimos actualizar tu información',
      message:
          'Ves lo último que guardamos. Desliza hacia abajo para intentar de '
          'nuevo.',
    ),
  );
}

/// Un monto con su plazo debajo: "$55.800" y "al mes".
class AmountPer extends StatelessWidget {
  const AmountPer(this.amount, this.per, {super.key});

  final int amount;
  final String per;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: isLargeText(context)
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          Cop.format(amount),
          semanticsLabel: Cop.spoken(amount),
          style: AppTypography.amount.copyWith(color: c.ink),
        ),
        Text(per, style: AppTypography.small.copyWith(color: c.inkMuted)),
      ],
    );
  }
}
