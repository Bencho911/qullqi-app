import 'dart:math' as math;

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
  const RowAmount(
    this.value, {
    super.key,
    this.muted = false,
    this.lost = false,
  });

  final int value;

  /// Ya no cuenta (algo pagado o cerrado).
  final bool muted;

  /// Es plata que se perdió. Va sin signo menos: el nombre de la fila ya lo
  /// dice ("Pérdida de octubre").
  final bool lost;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Text(
      Cop.format(value),
      semanticsLabel: Cop.spoken(value),
      style: AppTypography.amount.copyWith(
        color: lost
            ? c.danger
            : muted
            ? c.inkMuted
            : c.ink,
      ),
    );
  }
}

/// Una fila con su monto, cuyo detalle también trae montos o cantidades
/// ("F-0042 por $1.785.000").
///
/// Con miles de millones en un teléfono angosto, al lado del monto queda tan
/// poco ancho que el del detalle se partiría en dos. Ahí el de la fila baja a
/// su propia línea y todo se lee entero.
class AmountRow extends StatelessWidget {
  const AmountRow({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.amount,
    super.key,
    this.subtitleColor,
    this.semanticLabel,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final RowAmount amount;
  final Color? subtitleColor;
  final String? semanticLabel;
  final VoidCallback? onTap;

  /// Los márgenes, el círculo y el aire entre las tres columnas.
  static const double _taken =
      AppSpace.gutter * 2 + AppSize.leading + AppSpace.sm * 2;

  static const int _titleLines = 2;

  /// Si al lado del monto caben el nombre entero y cada palabra del detalle.
  bool _fits(BuildContext context, double width) {
    final free =
        width -
        _taken -
        longestWord(context, Cop.format(amount.value), AppTypography.amount);
    final name = TextPainter(
      text: TextSpan(text: title, style: AppTypography.strong),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: _titleLines,
    )..layout(maxWidth: math.max(0, free));
    final whole = !name.didExceedMaxLines;
    name.dispose();
    return whole && free >= longestWord(context, subtitle, AppTypography.small);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Con texto grande la fila ya lo baja sola.
      final beside = isLargeText(context) || _fits(context, box.maxWidth);
      return RowTile(
        leading: leading,
        title: title,
        subtitle: subtitle,
        subtitleColor: subtitleColor,
        value: beside ? amount : null,
        tags: [if (!beside) amount],
        showChevron: false,
        semanticLabel: semanticLabel,
        onTap: onTap,
      );
    },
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
          ? '$label: falta escribir el valor'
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
                  TitleText(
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
