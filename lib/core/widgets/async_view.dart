import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/states.dart';

/// Resuelve en un solo sitio lo que muestra un dato que puede tardar o
/// fallar: carga, error con reintento o contenido.
///
/// Mientras se actualiza conserva lo que ya se veía. [what] completa la frase
/// del error: "No pudimos cargar [what]".
class AsyncView<T> extends StatelessWidget {
  const AsyncView({
    required this.value,
    required this.what,
    required this.onRetry,
    required this.builder,
    super.key,
    this.loading,
  });

  final AsyncValue<T> value;

  /// "tus cuentas", "esta factura".
  final String what;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  /// Carga con la forma del contenido. Por defecto, filas.
  final Widget? loading;

  @override
  Widget build(BuildContext context) => switch (value) {
    AsyncValue(:final value?) => builder(value),
    AsyncError() => LoadError(what: what, onRetry: onRetry),
    _ => Semantics(
      label: 'Cargando $what',
      liveRegion: true,
      child: loading ?? const SkeletonRows(),
    ),
  };
}

/// "No pudimos cargar tus cuentas", con su reintento. No culpa al internet de
/// la persona: no sabemos si fue eso.
class LoadError extends StatelessWidget {
  const LoadError({required this.what, required this.onRetry, super.key});

  final String what;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: StateView(
      mood: StateMood.error,
      title: 'No pudimos cargar $what',
      message:
          'Puede ser tu internet o una falla nuestra. Lo que ya registraste '
          'sigue guardado.',
      actionLabel: 'Reintentar',
      onAction: onRetry,
    ),
  );
}
