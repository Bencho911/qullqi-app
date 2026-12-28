import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

/// El botón con que se confirma una hoja donde se escribe algo. El formulario
/// le dice qué hacer y cuándo está guardando.
class SheetAction {
  SheetAction(this.label, {required this.busyLabel});

  final String label;

  /// Mientras se guarda ("Invitando…").
  final String busyLabel;
  final ValueNotifier<bool> _busy = ValueNotifier(false);

  /// Lo que hace al tocarlo. Lo pone el formulario al abrirse.
  late VoidCallback onPressed;

  /// Lo muestra ocupado mientras dura [work].
  Future<bool> during(Future<bool> work) async {
    _busy.value = true;
    try {
      return await work;
    } finally {
      _busy.value = false;
    }
  }
}

/// Abre una hoja donde se escribe algo corto y se confirma con [action].
///
/// El botón va fijo al pie: dentro del contenido, con el teclado abierto,
/// bastan un aviso o la letra grande para que quede tapado. Solo se suelta, y
/// va al final, donde no caben el campo y él.
Future<T?> showFormSheet<T>(
  BuildContext context, {
  required String title,
  required SheetAction action,
  required WidgetBuilder builder,
}) => showAppSheet<T>(
  context,
  title: title,
  guarded: true,
  builder: (context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [builder(context), _ActionButton(action, fixed: false)],
  ),
  footer: (context) => _ActionButton(action, fixed: true),
);

/// Está en el pie y al final del contenido, y se ve en uno solo.
class _ActionButton extends StatelessWidget {
  const _ActionButton(this.action, {required this.fixed});

  final SheetAction action;
  final bool fixed;

  /// El alto en que caben el título de la hoja, un campo con su ayuda y el
  /// botón. Crece con la letra.
  static const double _room = AppSize.shortScreen / 2;

  /// Con un teléfono acostado o la letra muy grande, lo que deja el teclado es
  /// del campo.
  static bool _fits(BuildContext context) {
    final free =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    return free >= MediaQuery.textScalerOf(context).scale(_room);
  }

  @override
  Widget build(BuildContext context) {
    if (_fits(context) != fixed) return const SizedBox.shrink();
    final button = ValueListenableBuilder(
      valueListenable: action._busy,
      builder: (context, busy, _) => AppButton(
        label: action.label,
        loading: busy,
        loadingLabel: action.busyLabel,
        onPressed: () => action.onPressed(),
      ),
    );
    return fixed
        ? button
        : Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.md),
            child: button,
          );
  }
}
