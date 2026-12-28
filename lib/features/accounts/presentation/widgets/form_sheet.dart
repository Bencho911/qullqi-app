import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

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
/// El botón queda fijo encima del teclado: al final del contenido, en un
/// teléfono normal el teclado lo dejaba fuera de la vista. Donde no caben el
/// campo y el botón (acostado, o con la letra muy grande en un teléfono
/// pequeño) manda el campo, y el botón va después de él.
///
/// Con [guarded], cerrarla arrastrando no pierde lo escrito: [builder] lleva un
/// `DiscardGuard`. Va sin él lo que vale apenas se escribe.
Future<T?> showFormSheet<T>(
  BuildContext context, {
  required String title,
  required SheetAction action,
  required WidgetBuilder builder,
  bool guarded = true,
}) {
  final button = ListenableBuilder(
    listenable: action,
    builder: (_, _) => AppButton(
      label: action.label,
      loading: action._busy,
      loadingLabel: action.busyLabel,
      onPressed: () => action.onPressed(),
    ),
  );
  final fixed = _fitsWithKeyboard(context);
  return showAppSheet<T>(
    context,
    title: title,
    guarded: guarded,
    builder: fixed
        ? builder
        : (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              builder(context),
              Padding(
                padding: AppSpace.side.copyWith(top: AppSpace.lg),
                child: button,
              ),
            ],
          ),
    footer: fixed ? (_) => button : null,
  );
}

/// Si con el teclado abierto caben el título de la hoja, un campo con su
/// mensaje y el botón. Crecen con la letra.
///
/// Se decide antes de que el teclado suba, con lo que suele medir: cuatro de
/// cada diez partes del alto, y más de la mitad con el teléfono acostado.
bool _fitsWithKeyboard(BuildContext context) {
  final height = MediaQuery.sizeOf(context).height;
  final keyboard = height * (isShortLandscape(context) ? 0.55 : 0.42);
  return height - keyboard >= 174 + MediaQuery.textScalerOf(context).scale(144);
}
