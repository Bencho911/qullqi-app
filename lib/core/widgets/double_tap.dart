import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Cuánto esperan los toques cuando algo se abre o se cierra encima de la
/// pantalla (ver [withoutDoubleTap]). Las pruebas la ponen en cero.
final sheetArrivalProvider = Provider<Duration>(
  (_) => const Duration(milliseconds: 400),
);

/// Por un instante ningún toque llega a nada. El segundo de un doble toque era
/// para lo mismo que el primero, no para lo que quedó debajo del dedo.
void holdTaps(BuildContext context) => _shieldOf(context)();

VoidCallback _shieldOf(BuildContext context) {
  final overlay = Navigator.of(context, rootNavigator: true).overlay!;
  final wait = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(sheetArrivalProvider);
  return () {
    if (wait == Duration.zero || !overlay.mounted) return;
    final shield = OverlayEntry(builder: (_) => const AbsorbPointer());
    overlay.insert(shield);
    Timer(
      wait,
      () => shield
        ..remove()
        ..dispose(),
    );
  };
}

/// Abre algo encima de la pantalla con [open]. Apenas se abre, y apenas se
/// cierra, los toques esperan: ni eligen en lo que se abre, ni tocan el fondo
/// que lo cierra, ni la pantalla que queda atrás.
Future<T?> withoutDoubleTap<T>(
  BuildContext context,
  Future<T?> Function() open,
) async {
  final hold = _shieldOf(context);
  final answer = open();
  hold();
  final result = await answer;
  hold();
  return result;
}
