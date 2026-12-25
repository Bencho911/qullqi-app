import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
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
  final messenger = ScaffoldMessenger.of(context);
  final text = Text(
    message,
    semanticsLabel: Cop.spokenIn(message),
    style: AppTypography.strong.copyWith(color: c.page),
  );
  final action = !hasAction
      ? null
      : TextButton(
          style: TextButton.styleFrom(foregroundColor: c.page),
          onPressed: () {
            messenger.hideCurrentSnackBar();
            onAction?.call();
          },
          child: Text(actionLabel),
        );
  // Con texto grande la acción baja a su propia línea en vez de apretar el
  // mensaje.
  final stacked = action != null && isLargeText(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        width: math.min(
          MediaQuery.sizeOf(context).width - AppSpace.xl,
          AppSize.contentMax,
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          AppSpace.xs,
          AppSpace.xs,
          AppSpace.xs,
        ),
        duration: Duration(seconds: assisted ? 30 : (hasAction ? 8 : 4)),
        showCloseIcon: assisted,
        closeIconColor: c.page,
        content: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSize.touch),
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
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: AppSpace.xs),
                          text,
                          Transform.translate(
                            offset: const Offset(-AppSpace.sm, 0),
                            child: action,
                          ),
                        ],
                      )
                    : text,
              ),
              if (action != null && !stacked) action,
            ],
          ),
        ),
      ),
    );
}
