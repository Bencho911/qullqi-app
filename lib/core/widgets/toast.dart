import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/failure_in_sheet.dart';
import 'package:inti/core/widgets/page.dart' show hideKeyboard;

/// Cómo salió lo que se confirma en el aviso.
enum ToastKind {
  /// Quedó hecho.
  done,

  /// No se pudo; nada se perdió.
  failed,

  /// Un dato que conviene saber.
  info,
}

/// Cuánto dura un aviso: unos 14 caracteres por segundo es una lectura
/// tranquila.
Duration toastDuration(
  String message, {
  required bool hasAction,
  required bool assisted,
  required bool largeText,
}) {
  if (assisted) return const Duration(seconds: 30);
  final reading = 2 + message.length / 14;
  final seconds = math.max(hasAction ? 10.0 : 4.0, reading);
  return Duration(milliseconds: (seconds * (largeText ? 1500 : 1000)).round());
}

/// Aviso breve abajo: confirma algo que ya pasó y, si se puede, ofrece
/// deshacerlo. Nada que la persona deba atender vive solo aquí.
///
/// Dura lo que toma leerlo, y más si trae una acción o la letra es grande. Con
/// lector de pantalla o control por botones dura mucho más: hay que alcanzar a
/// llegar al botón.
///
/// La acción sirve una sola vez: un doble toque en "Deshacer" no puede deshacer
/// dos veces.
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
  // Con el teclado abierto taparía el campo que hay que corregir.
  if (kind == ToastKind.failed) {
    hideKeyboard();
    if (FailureInSheet.tell(message)) return;
  }
  final c = context.colors;
  final assisted = MediaQuery.accessibleNavigationOf(context);
  final hasAction = actionLabel != null;
  final messenger = ScaffoldMessenger.of(context);
  var used = false;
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
            // El aviso tarda un momento en irse: otro toque ya no cuenta.
            if (used) return;
            used = true;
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
        duration: toastDuration(
          message,
          hasAction: hasAction,
          assisted: assisted,
          largeText: isLargeText(context),
        ),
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
