import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Una pantalla que no tiene qué mostrar: está cargando, falló, o lo que se
/// buscaba ya no existe. En los tres casos el cielo llega hasta arriba.
class MissingPage extends StatelessWidget {
  const MissingPage({
    required this.title,
    required this.what,
    required this.value,
    required this.onRetry,
    required this.gone,
    super.key,
    this.skeleton = const SkySkeleton(),
    this.rows = 4,
    this.modal = false,
  });

  /// Cómo se llama la pantalla.
  final String title;

  /// "este grupo", para decir qué no cargó.
  final String what;
  final AsyncValue<Object?> value;
  final VoidCallback onRetry;

  /// Lo que se dice cuando ya no existe.
  final StateView gone;

  /// La cabecera mientras carga y cuántas filas van debajo.
  final Widget skeleton;
  final int rows;

  /// Se abrió como tarea: se cierra con X.
  final bool modal;

  @override
  Widget build(BuildContext context) {
    final state = value.settled;
    return AppPage.sky(
      title: title,
      modal: modal,
      header: state.hasValue || state.hasError
          ? const SizedBox.shrink()
          : skeleton,
      children: [
        switch (state) {
          AsyncValue(hasValue: true) => gone,
          AsyncError(:final isLoading) => LoadError(
            what: what,
            retrying: isLoading,
            onRetry: onRetry,
          ),
          _ => LoadingRows(what: what, count: rows, onRetry: onRetry),
        },
      ],
    );
  }
}

/// Una fila que carga lo suyo por su cuenta: le dice a [builder] si ya tarda
/// más de lo normal. "Cargando…" no se puede quedar ahí para siempre.
class SlowRow extends StatefulWidget {
  const SlowRow({required this.loading, required this.builder, super.key});

  final bool loading;
  final Widget Function({required bool slow}) builder;

  /// Lo que dice entonces, en lugar de "Cargando…". Tocar la fila lo vuelve a
  /// pedir.
  static const String message =
      'Está tardando más de lo normal. Toca para reintentar';

  @override
  State<SlowRow> createState() => _SlowRowState();
}

class _SlowRowState extends State<SlowRow> {
  Timer? _timer;
  bool _slow = false;

  void _restart() {
    _timer?.cancel();
    _slow = false;
    if (!widget.loading) return;
    _timer = Timer(slowAfter, () => setState(() => _slow = true));
  }

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(SlowRow old) {
    super.didUpdateWidget(old);
    if (old.loading != widget.loading) _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      // Cambia sola: el lector la dice sin que nadie la toque.
      liveRegion: _slow ? true : null,
      child: widget.builder(slow: _slow),
    ),
  );
}

/// El grupo ya no está: lo eliminaron, o el enlace es viejo.
StateView groupGone(BuildContext context) => StateView(
  mood: StateMood.nothing,
  title: 'Este grupo ya no existe',
  message: 'Puede que lo hayas eliminado.',
  actionLabel: 'Ver tus grupos',
  onAction: () => context.pushReplacement(Routes.groups),
);

/// En lugar de la cifra cuando no hay nada pendiente: "Estás a mano" dice más
/// que "$0".
class EvenFigure extends StatelessWidget {
  const EvenFigure({
    required this.label,
    required this.caption,
    super.key,
    this.text = 'Estás a mano',
  });

  final String label;
  final String text;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Es el nombre de la pantalla, que el lector ya dijo al abrirla.
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpace.xxs, bottom: 6),
              child: Text(
                label,
                style: AppTypography.strong.copyWith(color: c.ink),
              ),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              style: AppTypography.display.copyWith(color: c.ink),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xxs),
            child: Text(
              caption,
              semanticsLabel: Cop.spokenIn(caption),
              style: AppTypography.body.copyWith(color: c.onSkyMuted),
            ),
          ),
        ],
      ),
    );
  }
}
