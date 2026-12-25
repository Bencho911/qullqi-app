import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

/// Cómo salió lo que se confirma en el aviso.
enum ToastKind {
  /// Quedó hecho.
  done,

  /// No se pudo; nada se perdió.
  failed,

  /// Un dato que conviene saber.
  info,
}

/// Aviso breve abajo: confirma algo que ya pasó y, si se puede, ofrece
/// deshacerlo. Nada que la persona deba atender vive solo aquí.
///
/// Con lector de pantalla o control por botones dura mucho más: cuatro
/// segundos no alcanzan para llegar al botón.
void showToast(
  BuildContext context,
  String message, {
  ToastKind kind = ToastKind.done,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  switch (kind) {
    case ToastKind.done:
      Haptics.commit();
    case ToastKind.failed:
      Haptics.failure();
    case ToastKind.info:
      break;
  }
  final c = context.colors;
  final assisted = MediaQuery.accessibleNavigationOf(context);
  final hasAction = actionLabel != null;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // Con texto grande la acción baja a su propia línea.
        actionOverflowThreshold: 0.4,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.xs,
        ),
        duration: Duration(seconds: assisted ? 30 : (hasAction ? 10 : 4)),
        // Flutter deja fijo todo aviso con acción; aquí se va solo.
        persist: false,
        showCloseIcon: assisted,
        closeIconColor: c.page,
        content: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpace.xl),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  switch (kind) {
                    ToastKind.done => AppIcons.success,
                    ToastKind.failed => AppIcons.error,
                    ToastKind.info => AppIcons.info,
                  },
                  size: AppSize.icon,
                  color: c.page,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  message,
                  style: AppTypography.strong.copyWith(color: c.page),
                ),
              ),
            ],
          ),
        ),
        action: hasAction
            ? SnackBarAction(label: actionLabel, onPressed: onAction ?? () {})
            : null,
      ),
    );
}
