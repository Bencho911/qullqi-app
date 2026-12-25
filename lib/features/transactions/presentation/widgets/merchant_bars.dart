import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/merchant_history.dart';
import 'package:inti/features/transactions/presentation/widgets/sun_bars.dart';

/// Las veces que pasó lo mismo, al pie del cielo; el sol está en esta. Así un
/// cobro más alto, repetido o que subió se ve sin leer. Sigue [MerchantGround].
class MerchantBars extends StatelessWidget {
  const MerchantBars({required this.history, super.key});

  final MerchantHistory history;

  @override
  Widget build(BuildContext context) => SunBars(
    values: [for (final v in history.visits) v.amount],
    sunAt: history.current,
    semanticLabel: history.spoken,
  );
}

/// La tierra donde se apoyan las barras: dice de qué son.
class MerchantGround extends StatelessWidget {
  const MerchantGround({required this.history, super.key});

  final MerchantHistory history;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: BleedBox(
        color: c.ground,
        child: Padding(
          padding: AppSpace.side.copyWith(
            top: AppSpace.xxs + 2,
            bottom: AppSpace.xxs + 2,
          ),
          child: Text(
            history.label,
            style: AppTypography.micro.copyWith(color: c.onGround),
          ),
        ),
      ),
    );
  }
}
