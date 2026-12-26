import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';

/// Si la última factura cobraba IVA, la que sigue casi siempre también.
bool usuallyChargesIva(WidgetRef ref) =>
    ref.read(invoicesProvider).value?.firstOrNull?.chargesIva ?? true;

/// Monto al final de una fila.
class RowAmount extends StatelessWidget {
  const RowAmount(this.value, {super.key, this.muted = false});

  final int value;

  /// Ya no cuenta (algo pagado o cerrado).
  final bool muted;

  @override
  Widget build(BuildContext context) => Text(
    Cop.format(value),
    semanticsLabel: Cop.spoken(value),
    style: AppTypography.amount.copyWith(
      color: muted ? context.colors.inkMuted : context.colors.ink,
    ),
  );
}

/// El total del documento que se está escribiendo, encima del botón.
///
/// Con el teclado abierto en un teléfono bajo se esconde: ese alto es del campo
/// donde se escribe y del botón. Vuelve al cerrar el teclado.
class TotalNote extends StatelessWidget {
  const TotalNote({
    required this.base,
    required this.withIva,
    super.key,
    this.label = 'Total',
  });

  /// Valor antes de IVA.
  final int base;
  final bool withIva;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final iva = withIva ? ivaOf(base) : 0;
    final detail = !withIva
        ? 'Sin IVA'
        : base == 0
        ? 'Con IVA del 19 %'
        : 'Con ${Cop.format(iva)} de IVA';
    // Manda el alto que deja el teclado, no la posición del teléfono.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final free = MediaQuery.sizeOf(context).height - keyboard;
    if (keyboard > 0 && free < AppSize.shortScreen) {
      return const SizedBox.shrink();
    }
    return Semantics(
      container: true,
      label: base == 0
          ? '$label sin calcular'
          : '$label: ${Cop.spoken(base + iva)}'
                '${withIva ? ', con ${Cop.spoken(iva)} de IVA' : ', sin IVA'}',
      excludeSemantics: true,
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppTypography.strong.copyWith(color: c.ink)),
                // Con texto grande no sobra una línea: el IVA también se lee
                // junto a su interruptor.
                if (!isLargeText(context))
                  Text(
                    detail,
                    style: AppTypography.small.copyWith(color: c.inkMuted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            flex: 4,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                Cop.format(base + iva),
                style: AppTypography.figure.copyWith(
                  color: base == 0 ? c.inkMuted : c.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Cobrar IVA del 19 %", con cuánto suma mientras se escribe el valor.
class IvaTile extends StatelessWidget {
  const IvaTile({
    required this.value,
    required this.base,
    required this.onChanged,
    super.key,
  });

  final bool value;

  /// Valor antes de IVA.
  final int base;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchTile(
    title: 'Cobrar IVA del 19 %',
    subtitle: !value
        ? 'Actívalo si eres responsable de IVA.'
        : base == 0
        ? 'Se suma al valor.'
        : 'Suma ${Cop.format(ivaOf(base))} al valor.',
    value: value,
    onChanged: onChanged,
  );
}
