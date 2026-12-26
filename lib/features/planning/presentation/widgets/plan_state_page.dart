import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/widgets/widgets.dart';

/// Un plan que todavía no se puede mostrar: está cargando, falló o ya no
/// existe. En los tres casos el cielo llega hasta arriba, como en la pantalla
/// que se esperaba.
class PlanStatePage<T extends Object> extends StatelessWidget {
  const PlanStatePage({
    required this.title,
    required this.value,
    required this.what,
    required this.onRetry,
    required this.gone,
    super.key,
    this.modal = false,
    this.skeleton = const SkySkeleton(),
  });

  final String title;

  /// De donde sale el plan. Con datos y sin él, es que ya no existe.
  final AsyncValue<T> value;

  /// "este presupuesto".
  final String what;
  final VoidCallback onRetry;

  /// Qué decir si ya no existe.
  final Widget gone;
  final bool modal;

  /// La cabecera mientras carga, con las medidas de la que llega.
  final Widget skeleton;

  @override
  Widget build(BuildContext context) => AppPage.sky(
    title: title,
    modal: modal,
    // El paisaje de una falla o de "ya no existe" trae su propio cielo.
    header: value.hasValue || value.hasError
        ? const SizedBox.shrink()
        : skeleton,
    children: [
      AsyncView<T>(
        value: value,
        what: what,
        loading: LoadingRows(count: 5, onRetry: onRetry),
        onRetry: onRetry,
        builder: (_) => gone,
      ),
    ],
  );
}
