import 'package:flutter/material.dart';

import 'package:inti/core/widgets/app_button.dart';
import 'package:inti/core/widgets/sheets.dart';

/// El botón que termina una hoja donde se escribe algo. Va fuera del
/// formulario, así que este le dice qué hacer, cómo se llama y cuándo está
/// ocupado.
class SheetAction extends ChangeNotifier {
  SheetAction(this._label, {this.busyLabel = 'Un momento…'});

  /// "Guardar renovación". Puede cambiar con lo que se escribe ("Anotar 2
  /// deudas").
  String get label => _label;
  String _label;
  set label(String value) {
    if (value == _label) return;
    _label = value;
    notifyListeners();
  }

  /// Mientras se guarda ("Guardando…").
  final String busyLabel;
  bool _busy = false;

  /// Lo que hace al tocarlo. Lo pone el formulario al abrirse.
  late VoidCallback onPressed;

  /// Lo muestra ocupado mientras dura [work].
  Future<bool> during(Future<bool> work) async {
    // El segundo de un doble toque no lo suelta antes de tiempo.
    if (_busy) return await work;
    _setBusy(true);
    try {
      return await work;
    } finally {
      _setBusy(false);
    }
  }

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }
}

/// Abre una hoja donde se escribe algo y se termina con [action].
///
/// El botón es el pie de la hoja: queda fijo encima del teclado. Al final del
/// contenido, en un teléfono normal el teclado lo dejaba fuera de la vista.
///
/// Con [guarded], cerrarla arrastrando no pierde lo escrito: [builder] lleva un
/// `DiscardGuard`. Va sin él lo que vale apenas se escribe.
Future<T?> showFormSheet<T>(
  BuildContext context, {
  required String title,
  required SheetAction action,
  required WidgetBuilder builder,
  bool guarded = true,
}) => showAppSheet<T>(
  context,
  title: title,
  guarded: guarded,
  builder: builder,
  footer: (_) => ListenableBuilder(
    listenable: action,
    builder: (_, _) => AppButton(
      label: action.label,
      loading: action._busy,
      loadingLabel: action.busyLabel,
      onPressed: () => action.onPressed(),
    ),
  ),
);
