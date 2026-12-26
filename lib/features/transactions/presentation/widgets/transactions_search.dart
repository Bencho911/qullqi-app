import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

/// El buscador de una lista de movimientos. Al empezar a escribir sube hasta
/// la barra: con el teclado abierto, los resultados quedan a la vista.
class TransactionsSearch extends StatelessWidget {
  const TransactionsSearch({
    required this.hint,
    required this.value,
    required this.onChanged,
    super.key,
    this.trailing,
  });

  final String hint;
  final String value;
  final ValueChanged<String> onChanged;

  /// Un botón al lado ("Más opciones").
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(
      top: AppSpace.md,
      right: trailing == null ? null : AppSpace.xs,
    ),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) return;
        Scrollable.ensureVisible(
          context,
          duration: AppMotion.of(context, AppMotion.standard),
          curve: AppMotion.enter,
        );
      },
      child: Row(
        children: [
          Expanded(
            // Sin la ayuda flotante del botón de borrar: al desplazar la lista,
            // Flutter lo dejaba al alcance del lector cuando ya no se ve. El
            // lector dice igual cómo se llama.
            child: TooltipVisibility(
              visible: false,
              child: SearchField(
                hint: hint,
                value: value,
                onChanged: onChanged,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}
