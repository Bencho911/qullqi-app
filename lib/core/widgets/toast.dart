import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/failure_in_sheet.dart';
import 'package:inti/core/widgets/page.dart' show hideKeyboard;
import 'package:inti/core/widgets/undo.dart' show lastingContext;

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

/// La acción que devuelve lo que se acaba de confirmar.
const String _undoLabel = 'Deshacer';

/// Retira el aviso que haya, al empezar otra acción. Era de la anterior: quien
/// acaba de borrar algo tocaría ese "Deshacer" creyendo que lo devuelve, y una
/// falla que ya se resolvió quedaría encima de la pantalla siguiente.
void clearToast(BuildContext context) =>
    dropToasts(ScaffoldMessenger.maybeOf(context));

/// Lo mismo desde donde no hay pantalla, al cerrar la sesión. También se olvida
/// el que esperaba a que se cerrara una hoja.
void dropToasts(ScaffoldMessengerState? messenger) {
  _actions++;
  messenger?.clearSnackBars();
}

/// Cuántas acciones se han empezado: un aviso que espera a que se cierre una
/// hoja ya no sale si después se empezó otra.
int _actions = 0;

/// Si se puede hacer lo que ofrece un aviso. Al cerrar la sesión, no: lo que se
/// estaba guardando en ese momento ya no deja "Deshacer".
void allowToastActions({required bool allowed}) => _canAct = allowed;

bool _canAct = true;

/// Aviso breve abajo: confirma algo que ya pasó y, si se puede, ofrece
/// deshacerlo. Nada que la persona deba atender vive solo aquí.
///
/// Dura lo que toma leerlo, y más si trae una acción o la letra es grande. Con
/// lector de pantalla, control por botones o teclado físico dura mucho más: hay
/// que alcanzar a llegar al botón. "Deshacer" además responde a Ctrl + Z.
///
/// La acción sirve una sola vez: un doble toque en "Deshacer" no puede deshacer
/// dos veces.
///
/// Si hay una hoja al frente sale cuando se cierre: detrás de ella pasaría su
/// tiempo sin que nadie lo viera, con su "Deshacer". Lo mismo en una pantalla
/// donde solo cabría encima de las teclas.
void showToast(
  BuildContext context,
  String message, {
  ToastKind kind = ToastKind.done,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (onAction != null && !_canAct) return;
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
    if (FailureInSheet.tell(
      message,
      actionLabel: actionLabel,
      onAction: onAction,
    )) {
      return;
    }
  }
  if (FailureInSheet.covering == null) {
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      return _show(context, message, kind, actionLabel, onAction);
    }
    // Un enlace cerró la pantalla que lo dice, y todavía se está armando la
    // siguiente.
    return WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      _show(context, message, kind, actionLabel, onAction);
    });
  }
  final action = _actions;
  // Quien avisa puede ser la misma hoja que se está cerrando.
  final root = lastingContext(context);
  unawaited(
    _untilClear().then((_) {
      if (!root.mounted || action != _actions) return;
      _show(root, message, kind, actionLabel, onAction);
    }),
  );
}

/// Hasta que no quede nada al frente que lo tape. La hoja que se cierra puede
/// abrir otra enseguida: se sabe en el cuadro siguiente.
Future<void> _untilClear() async {
  final front = FailureInSheet.covering;
  if (front == null) return;
  await front.popped;
  await WidgetsBinding.instance.endOfFrame;
  await _untilClear();
}

void _show(
  BuildContext context,
  String message,
  ToastKind kind,
  String? actionLabel,
  VoidCallback? onAction,
) {
  final hasAction = actionLabel != null;
  final keyboard =
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
  final assisted =
      MediaQuery.accessibleNavigationOf(context) || (keyboard && hasAction);
  final messenger = ScaffoldMessenger.of(context);
  var used = false;
  void act() {
    // El aviso tarda un momento en irse: otro toque ya no cuenta.
    if (used) return;
    used = true;
    messenger.hideCurrentSnackBar();
    onAction?.call();
  }

  final undoes = actionLabel == _undoLabel;
  // Donde suele haber teclado, el aviso dice con qué se deshace. En un teléfono
  // le quitaría lugar al mensaje.
  final hint =
      undoes &&
      keyboard &&
      MediaQuery.sizeOf(context).width > AppSize.contentMax;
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
        content: _ToastBody(
          message,
          kind: kind,
          actionLabel: actionLabel,
          onAction: act,
          undoes: undoes,
          hint: hint,
        ),
      ),
    );
}

/// Lo que dice el aviso y su botón. Toma los colores al dibujarse: si se cambia
/// de día a noche con el aviso a la vista, se sigue leyendo.
class _ToastBody extends StatelessWidget {
  const _ToastBody(
    this.message, {
    required this.kind,
    required this.actionLabel,
    required this.onAction,
    required this.undoes,
    required this.hint,
  });

  final String message;
  final ToastKind kind;
  final String? actionLabel;
  final VoidCallback onAction;

  /// "Deshacer" también responde al teclado.
  final bool undoes;

  /// Dice con qué tecla se deshace.
  final bool hint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = actionLabel;
    final text = Text(
      message,
      semanticsLabel: Cop.spokenIn(message),
      style: AppTypography.strong.copyWith(color: c.page),
    );
    final button = label == null
        ? null
        : TextButton(
            style: TextButton.styleFrom(foregroundColor: c.page),
            onPressed: onAction,
            child: !hint
                ? Text(label)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpace.xs,
                    children: [
                      Text(label),
                      Text(
                        context.isApple ? 'Cmd+Z' : 'Ctrl+Z',
                        style: AppTypography.small.copyWith(color: c.page),
                      ),
                    ],
                  ),
          );
    final action = undoes
        ? _UndoKeys(onUndo: onAction, child: button!)
        : button;
    // Con texto grande la acción baja a su propia línea en vez de apretar el
    // mensaje.
    final stacked = action != null && isLargeText(context);
    return ConstrainedBox(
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
    );
  }
}

/// Ctrl + Z (Cmd + Z en Apple) deshace mientras el aviso está a la vista: con
/// el tabulador habría que recorrer toda la pantalla para llegar al botón.
class _UndoKeys extends StatefulWidget {
  const _UndoKeys({required this.onUndo, required this.child});

  final VoidCallback onUndo;
  final Widget child;

  @override
  State<_UndoKeys> createState() => _UndoKeysState();
}

class _UndoKeysState extends State<_UndoKeys> {
  static const List<SingleActivator> _keys = [
    SingleActivator(LogicalKeyboardKey.keyZ, control: true),
    SingleActivator(LogicalKeyboardKey.keyZ, meta: true),
  ];

  @override
  void initState() {
    super.initState();
    // Solo le llega lo que nadie más usó: en un campo, deshace lo escrito.
    FocusManager.instance.addLateKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeLateKeyEventHandler(_onKey);
    super.dispose();
  }

  KeyEventResult _onKey(KeyEvent event) {
    // Con la app bloqueada el aviso sigue debajo, quieto y sin verse.
    if (!TickerMode.valuesOf(context).enabled) return KeyEventResult.ignored;
    if (!_keys.any((k) => k.accepts(event, HardwareKeyboard.instance))) {
      return KeyEventResult.ignored;
    }
    widget.onUndo();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
