import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/core/api/api_exception.dart';
import 'package:inti/core/widgets/double_tap.dart';
import 'package:inti/core/widgets/toast.dart';
import 'package:inti/core/widgets/undo.dart';

/// Cuánto se espera una respuesta del banco o del servidor antes de soltar a la
/// persona.
const Duration busyLimit = Duration(seconds: 45);

/// Una acción a la vez. Mientras la primera no termine, los toques siguientes
/// no hacen nada: así una factura no se cobra dos veces por un doble toque.
///
/// ```dart
/// AppButton(
///   label: 'Registrar gasto',
///   loadingLabel: 'Guardando…',
///   loading: busy,
///   onPressed: _save,
/// )
///
/// Future<void> _save() async {
///   final ok = await runBusy(
///     () => ref.read(ledgerProvider).post(draft),
///     failed: 'No pudimos guardar el gasto. Intenta de nuevo.',
///   );
///   if (ok && mounted) context.finish();
/// }
/// ```
///
/// La pantalla se protege con `DiscardGuard(busy: busy)`: no se puede salir a
/// medias, y al terminar se cierra con `finish`, nunca con `pop` a secas.
mixin BusyAction<W extends StatefulWidget> on State<W> {
  /// La que está en curso. Se completa al terminar, bien o mal.
  Completer<void>? _running;

  /// Hay una acción en curso.
  bool get busy => _running != null;

  /// Corre [action] si no hay otra en curso. Si falla, avisa con [failed]: qué
  /// no se hizo y qué hacer; o con la explicación del servidor, si la da (ver
  /// [Explained]). Devuelve `true` si terminó bien.
  ///
  /// Avisa aunque la pantalla ya no esté: un gasto que no quedó no se puede
  /// perder en silencio.
  ///
  /// [limit] va en `null` cuando se espera a la persona y no a un servidor (la
  /// huella, la hoja de compartir): nadie elige contra el reloj.
  ///
  /// Con [inTurn], si hay otra en curso espera a que termine en vez de no hacer
  /// nada. Es para lo que ya se decidió en una hoja, sobre otra fila de la
  /// lista: olvidarlo sin decir nada sería perder una respuesta.
  Future<bool> runBusy(
    Future<void> Function() action, {
    required String failed,
    Duration? limit = busyLimit,
    bool inTurn = false,
  }) async {
    if (busy && !inTurn) return false;
    final root = lastingContext(context);
    clearToast(root);
    while (busy) {
      await _running!.future;
    }
    final running = _running = Completer<void>();
    if (mounted) setState(() {});
    try {
      final work = action();
      await (limit == null ? work : work.timeout(limit));
      return true;
    } on TimeoutException {
      if (root.mounted) {
        showToast(
          root,
          'No sabemos si quedó: la respuesta no llegó. Revísalo antes de '
          'intentarlo otra vez.',
          kind: ToastKind.failed,
        );
      }
      return false;
    } on Object catch (e) {
      if (root.mounted) {
        showToast(root, explain(e, failed), kind: ToastKind.failed);
      }
      return false;
    } finally {
      _running = null;
      running.complete();
      if (mounted) setState(() {});
    }
  }
}

/// Lo que el servidor sabe decir mejor que la pantalla ("Esa factura ya está
/// pagada") o, si no explicó nada, [failed].
String explain(Object error, String failed) =>
    (error is Explained ? error.explanation : null) ?? failed;

/// Lo mismo para una acción suelta (una opción de una hoja que ya se cerró):
/// si falla, lo dice en vez de quedarse callada, también si la persona ya salió
/// de la pantalla.
Future<bool> runOrExplain(
  BuildContext context,
  Future<void> Function() action, {
  required String failed,
}) async {
  final root = lastingContext(context);
  clearToast(root);
  try {
    await action();
    return true;
  } on Object catch (e) {
    if (root.mounted) {
      showToast(root, explain(e, failed), kind: ToastKind.failed);
    }
    return false;
  }
}

/// Cerrar la pantalla que terminó su tarea.
///
/// `mounted` no alcanza para saber si sigue al frente: una pantalla que se está
/// yendo todavía está montada, y `pop` cerraría la de abajo. Aquí, si ya no
/// está, no pasa nada; y si tiene una hoja encima, se cierra con ella.
extension FinishTask on BuildContext {
  bool _bringToFront() {
    final route = ModalRoute.of(this);
    if (route == null || !route.isActive) return false;
    if (!route.isCurrent) {
      Navigator.of(this).popUntil((r) => identical(r, route));
    }
    return true;
  }

  /// La cierra, con [result] para quien la abrió.
  void finish<T extends Object?>([T? result]) {
    if (_bringToFront()) leave(result);
  }

  /// Cierra la pantalla de algo que se acaba de eliminar. Si la persona ya
  /// abrió otra cosa encima, esa no se toca, con lo que lleve escrito: al
  /// volver encuentra que esto ya no está. Dice si se cerró.
  bool leaveGone() {
    if (!(ModalRoute.of(this)?.isCurrent ?? false)) return false;
    leave<void>();
    return true;
  }

  /// La cambia por [location] (el detalle de lo que se acaba de crear).
  void finishTo(String location, {Object? extra}) {
    if (!_bringToFront()) return;
    unawaited(GoRouter.of(this).pushReplacement<void>(location, extra: extra));
  }

  /// La X y la flecha: pregunta si hay algo escrito y, si no hay a dónde volver
  /// (se abrió desde un enlace), va al Inicio.
  Future<void> close() async {
    final handled = await Navigator.of(this).maybePop();
    if (!handled && mounted) leave();
  }

  /// Vuelve a la pantalla anterior. Si no hay (se abrió desde un enlace), al
  /// Inicio: la app nunca se queda sin pantalla.
  ///
  /// El segundo de un doble toque en "Eliminar" no abre lo que quede debajo.
  void leave<T extends Object?>([T? result]) {
    holdTaps(this);
    final navigator = Navigator.of(this);
    if (navigator.canPop()) {
      navigator.pop(result);
    } else {
      GoRouter.maybeOf(this)?.go(homeLocation);
    }
  }
}

/// La primera pestaña: a donde se vuelve cuando no hay nada más abajo.
const String homeLocation = '/inicio';
