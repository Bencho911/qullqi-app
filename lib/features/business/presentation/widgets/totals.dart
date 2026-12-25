import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';

/// Un teléfono acostado.
const double _lowHeight = 480;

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
    style: AppTypography.amount.copyWith(
      color: muted ? context.colors.inkMuted : context.colors.ink,
    ),
  );
}

/// El total del documento que se está escribiendo, encima del botón: siempre
/// a la vista, también con el teclado abierto.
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
        : '${Cop.format(base)} más ${Cop.format(iva)} de IVA';
    // Acostado y con el teclado abierto no queda alto: manda el campo.
    if (MediaQuery.viewInsetsOf(context).bottom > 0 &&
        MediaQuery.sizeOf(context).height < _lowHeight) {
      return const SizedBox.shrink();
    }
    return Semantics(
      container: true,
      label: base == 0
          ? '$label sin calcular'
          : '$label: ${Cop.spoken(base + iva)}'
                '${withIva ? ', con ${Cop.spoken(iva)} de IVA' : ', sin IVA'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // La línea de la suma: también separa el pie de lo que se desplaza.
          const Divider(),
          const SizedBox(height: AppSpace.sm),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  label,
                  style: AppTypography.strong.copyWith(color: c.ink),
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
          // Con texto grande y el teclado abierto no sobra una línea: el IVA
          // también se lee junto a su interruptor.
          if (!isLargeText(context))
            Text(
              detail,
              textAlign: TextAlign.end,
              style: AppTypography.small.copyWith(color: c.inkMuted),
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
