import 'dart:async';

import 'package:flutter/material.dart';

import 'package:inti/core/widgets/busy.dart';
import 'package:inti/core/widgets/toast.dart';

/// Contexto que sigue vivo aunque se cierre la pantalla: para avisar cómo
/// salió algo, y deshacerlo, desde donde la persona haya quedado.
BuildContext lastingContext(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).context;

/// Confirma algo que quedó hecho y deja deshacerlo, aunque la persona ya haya
/// salido de la pantalla donde lo hizo.
///
/// [undone] dice cómo quedó después de deshacer, y [failed], qué no se pudo.
void showUndo(
  BuildContext context,
  String message, {
  required Future<void> Function() undo,
  required String undone,
  String failed = 'No pudimos deshacerlo. Intenta de nuevo.',
}) {
  final root = lastingContext(context);
  showToast(
    root,
    message,
    actionLabel: 'Deshacer',
    onAction: () => unawaited(_undo(root, undo, undone, failed)),
  );
}

Future<void> _undo(
  BuildContext root,
  Future<void> Function() undo,
  String undone,
  String failed,
) async {
  try {
    await undo();
  } on Object catch (e) {
    // El aviso con el botón ya se fue: se vuelve a ofrecer aquí, o no habría
    // cómo hacer caso a "intenta de nuevo".
    if (!root.mounted) return;
    return showToast(
      root,
      explain(e, failed),
      kind: ToastKind.failed,
      actionLabel: 'Deshacer',
      onAction: () => unawaited(_undo(root, undo, undone, failed)),
    );
  }
  if (root.mounted) showToast(root, undone, kind: ToastKind.info);
}

/// Hace un cambio y avisa, con "Deshacer" si se puede. Si falla, dice qué no se
/// hizo. Sirve aunque la pantalla se cierre mientras tanto.
///
/// [done] es cómo quedó, y [undone], cómo queda si se deshace.
Future<bool> changeAndTell(
  BuildContext context,
  Future<void> Function() change, {
  required String done,
  Future<void> Function()? undo,
  String undone = 'Quedó como estaba',
  String failed = 'No pudimos guardar el cambio. Intenta de nuevo.',
}) async {
  final root = lastingContext(context);
  final ok = await runOrExplain(root, change, failed: failed);
  if (!ok || !root.mounted) return ok;
  if (undo == null) {
    showToast(root, done);
  } else {
    showUndo(root, done, undo: undo, undone: undone);
  }
  return ok;
}

/// Elimina algo que se puede devolver: lo hace de una vez y ofrece
/// "Deshacer", en vez de preguntar antes.
///
/// [what] lo nombra en una frase: "la factura F-0042".
Future<void> removeWithUndo(
  BuildContext context, {
  required String what,
  required Future<void> Function() remove,
  required Future<void> Function() restore,
}) async {
  final root = lastingContext(context);
  final ok = await runOrExplain(
    root,
    remove,
    failed: 'No pudimos eliminar $what. Sigue en tu lista.',
  );
  if (!ok || !root.mounted) return;
  showUndo(
    root,
    'Eliminamos $what',
    undo: restore,
    undone: 'Devolvimos $what a tu lista',
    failed: 'No pudimos devolver $what. Intenta de nuevo.',
  );
}
