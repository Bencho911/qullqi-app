import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

/// La cifra mientras carga: mismas medidas que `Figure`, sin número.
class FigureSkeleton extends StatelessWidget {
  const FigureSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: AppSpace.side,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 6),
        Skeleton(width: 120, height: 20, onSky: true),
        SizedBox(height: AppSpace.sm),
        Skeleton(width: 248, height: 44, onSky: true),
        SizedBox(height: AppSpace.sm),
        Skeleton(width: 216, onSky: true),
        SizedBox(height: AppSpace.lg),
      ],
    ),
  );
}
