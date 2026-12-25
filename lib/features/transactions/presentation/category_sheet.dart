import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';

/// Lo que se eligió en [pickCategory].
@immutable
class CategoryChoice {
  const CategoryChoice(this.id, {this.always = false});

  final String id;

  /// Usarla de ahora en adelante para ese comercio.
  final bool always;
}

/// Abre la lista de categorías. Con [merchant] ofrece usar la elegida siempre
/// para ese comercio. Devuelve `null` si se cerró sin elegir.
Future<CategoryChoice?> pickCategory(
  BuildContext context, {
  String? selected,
  String? merchant,
}) {
  final always = ValueNotifier(false);
  return showAppSheet<CategoryChoice>(
    context,
    title: 'Categoría',
    builder: (context) => RowGroup(
      children: [
        for (final c in Categories.pickable)
          RowTile(
            leading: CategoryIcon(c),
            title: c.name,
            selected: c.id == selected,
            showChevron: false,
            trailing: c.id == selected ? const _Chosen() : null,
            onTap: () {
              Haptics.select();
              Navigator.of(context)
                  .pop(CategoryChoice(c.id, always: always.value));
            },
          ),
      ],
    ),
    footer: merchant == null
        ? null
        : (context) => ValueListenableBuilder(
            valueListenable: always,
            builder: (context, on, _) => SwitchTile(
              padding: EdgeInsets.zero,
              title: 'Usar siempre para este comercio',
              subtitle: on
                  ? 'Lo próximo de $merchant queda en la que elijas.'
                  : null,
              value: on,
              onChanged: (v) => always.value = v,
            ),
          ),
  );
}

class _Chosen extends StatelessWidget {
  const _Chosen();

  @override
  Widget build(BuildContext context) =>
      Icon(AppIcons.check, color: context.colors.action);
}
