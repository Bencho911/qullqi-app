import 'package:flutter/widgets.dart';

import 'package:inti/core/widgets/toast.dart';

/// Una acción a la vez. Mientras la primera no termine, los toques siguientes
/// no hacen nada: así una factura no se cobra dos veces por un doble toque.
///
/// ```dart
/// AppButton(
///   label: 'Guardar gasto',
///   loadingLabel: 'Guardando…',
///   loading: busy,
///   onPressed: _save,
/// )
///
/// Future<void> _save() async {
///   final ok = await runBusy(
///     () => ref.read(ledgerProvider).add(draft),
///     failed: 'No pudimos guardar el gasto. Intenta de nuevo.',
///   );
///   if (ok && mounted) context.pop();
/// }
/// ```
mixin BusyAction<W extends StatefulWidget> on State<W> {
  bool _busy = false;

  /// Hay una acción en curso.
  bool get busy => _busy;

  /// Corre [action] si no hay otra en curso. Si falla, avisa con [failed]: qué
  /// no se hizo y qué hacer. Devuelve `true` si terminó bien.
  Future<bool> runBusy(
    Future<void> Function() action, {
    required String failed,
  }) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await action();
      return true;
    } on Object {
      if (mounted) showToast(context, failed, kind: ToastKind.failed);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Lo mismo para una acción suelta (una opción de una hoja que ya se cerró):
/// si falla, lo dice en vez de quedarse callada.
Future<bool> runOrExplain(
  BuildContext context,
  Future<void> Function() action, {
  required String failed,
}) async {
  try {
    await action();
    return true;
  } on Object {
    if (context.mounted) showToast(context, failed, kind: ToastKind.failed);
    return false;
  }
}
