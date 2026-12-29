import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/notice.dart';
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
    this.section = false,
  });

  final AsyncValue<T> value;

  /// "tus cuentas", "esta factura".
  final String what;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  /// Carga con la forma del contenido. Por defecto, filas.
  final Widget? loading;

  /// Es una parte de la pantalla: si falla, lo dice un aviso en su sitio y no
  /// un paisaje, que parece el comienzo de otra pantalla.
  final bool section;

  @override
  Widget build(BuildContext context) => switch (value.settled) {
    AsyncValue(:final value?) => builder(value),
    final AsyncError<T> e when section => SectionError(
      what: what,
      retrying: e.isLoading,
      onRetry: onRetry,
    ),
    final AsyncError<T> e => LoadError(
      what: what,
      retrying: e.isLoading,
      onRetry: onRetry,
    ),
    _ => Semantics(
      label: 'Cargando $what',
      liveRegion: true,
      child: loading ?? SkeletonRows(onRetry: onRetry),
    ),
  };
}

/// "No pudimos cargar tus cuentas", con su reintento. No culpa al internet de
/// la persona: no sabemos si fue eso.
///
/// Mientras se vuelve a pedir el dato el botón lo muestra, y si vuelve a
/// fallar lo dice: un botón que no cambia nada parece dañado.
class LoadError extends StatefulWidget {
  const LoadError({
    required this.what,
    required this.onRetry,
    super.key,
    this.retrying = false,
  });

  final String what;
  final VoidCallback onRetry;

  /// Se está volviendo a pedir (`value.isLoading`).
  final bool retrying;

  @override
  State<LoadError> createState() => _LoadErrorState();
}

class _LoadErrorState extends State<LoadError> {
  /// La persona tocó "Reintentar" y todavía no hay respuesta.
  bool _asked = false;

  /// Ya se reintentó y volvió a fallar.
  bool _again = false;

  @override
  void didUpdateWidget(LoadError old) {
    super.didUpdateWidget(old);
    if (!_asked || !old.retrying || widget.retrying) return;
    _asked = false;
    _again = true;
    Haptics.failure();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: StateView(
      mood: StateMood.error,
      title: 'No pudimos cargar ${widget.what}',
      message: _again
          ? 'Sigue sin cargar. Revisa tu internet y prueba en un momento.'
          : 'Puede ser tu internet o una falla nuestra. Lo que ya registraste '
                'sigue guardado.',
      actionLabel: 'Reintentar',
      busyLabel: widget.retrying ? 'Cargando…' : null,
      onAction: () {
        _asked = true;
        widget.onRetry();
      },
    ),
  );
}

/// Lo mismo para una parte de la pantalla: un aviso en el lugar de lo que
/// falta.
class SectionError extends StatelessWidget {
  const SectionError({
    required this.what,
    required this.onRetry,
    super.key,
    this.title,
    this.retrying = false,
  });

  final String what;

  /// En lugar de "No pudimos cargar [what]", cuando otra frase dice mejor qué
  /// falta.
  final String? title;
  final VoidCallback onRetry;
  final bool retrying;

  @override
  Widget build(BuildContext context) => InlineNotice(
    icon: AppIcons.offline,
    title: title ?? 'No pudimos cargar $what',
    actionLabel: 'Reintentar',
    busyLabel: retrying ? 'Cargando…' : null,
    onAction: onRetry,
  );
}

/// La última actualización falló y se ve lo anterior: lo dice y deja
/// reintentar. Va en toda pantalla con cifras: sin esto, lo de ayer se lee como
/// lo de hoy.
class StaleNotice extends StatelessWidget {
  const StaleNotice({
    required this.sources,
    required this.what,
    required this.onRetry,
    super.key,
  });

  final List<AsyncValue<Object?>> sources;

  /// "tus facturas".
  final String what;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => !anyStale(sources)
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: AppSpace.md),
          child: InlineNotice(
            icon: AppIcons.offline,
            title: 'No pudimos actualizar $what',
            message: 'Ves lo último que guardamos.',
            actionLabel: 'Reintentar',
            busyLabel: sources.any((s) => s.hasError && s.isLoading)
                ? 'Cargando…'
                : null,
            onAction: onRetry,
          ),
        );
}
