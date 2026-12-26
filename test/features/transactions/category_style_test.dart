import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';

void main() {
  test('el verde es solo para la plata que entra', () {
    for (final c in Categories.all) {
      expect(
        categoryHue(c.id) == Hue.green,
        c == Categories.fees,
        reason: c.name,
      );
    }
    // Una que no conocemos no se disfraza de otra.
    expect(categoryHue('xx'), Hue.neutral);
  });

  test(
    'cada categoría tiene su propio ícono, y ninguno es el del efectivo',
    () {
      final icons = {for (final c in Categories.all) c.icon};
      expect(icons, hasLength(Categories.all.length));
      expect(icons, isNot(contains(AppIcons.cash)));
    },
  );
}
