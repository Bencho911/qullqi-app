import 'package:flutter/widgets.dart';

import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Tono de cada categoría. Son seis colores para once categorías: el ícono
/// dice cuál es, el color ayuda a encontrarla en una lista larga.
Hue categoryHue(String id) => switch (id) {
  // El verde es solo para la plata que entra.
  'honorarios' => Hue.green,
  'transporte' || 'entre-personas' => Hue.blue,
  'salidas' => Hue.orange,
  'salud' => Hue.red,
  'mercado' || 'hogar' => Hue.ochre,
  'software' || 'suscripciones' => Hue.violet,
  _ => Hue.neutral,
};

/// Círculo de una categoría.
class CategoryIcon extends StatelessWidget {
  const CategoryIcon(this.category, {super.key, this.size});

  final Category category;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tint = category == Categories.internal
        ? Tint(c.transfer, c.transferSoft)
        : c.hue(categoryHue(category.id));
    return size == null
        ? LeadingIcon(category.icon, tint: tint)
        : LeadingIcon(category.icon, tint: tint, size: size!);
  }
}
