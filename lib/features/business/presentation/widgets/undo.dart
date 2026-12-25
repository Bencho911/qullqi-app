import 'dart:async';

import 'package:flutter/material.dart';

import 'package:inti/core/widgets/widgets.dart';

/// Contexto que sigue vivo aunque se cierre la pantalla: para avisar cómo
/// salió algo que terminó después de salir.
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
  required String failed,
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
  final ok = await runOrExplain(root, undo, failed: failed);
  if (ok && root.mounted) showToast(root, undone, kind: ToastKind.info);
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
