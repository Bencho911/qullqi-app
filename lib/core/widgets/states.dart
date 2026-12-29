import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/app_button.dart';
import 'package:inti/core/widgets/landscape.dart';
import 'package:inti/core/widgets/page.dart';

/// Qué cuenta el paisaje de un estado. El sol dice cómo está la cosa.
enum StateMood {
  /// Aún no hay nada: el sol está por salir.
  empty,

  /// Lo que se buscaba ya no está, o no aplica: el sol descansa en el
  /// horizonte.
  nothing,

  /// Algo falló: el sol se escondió. Es el único estado sin sol.
  error,

  /// Quedó hecho, o no queda nada por hacer: sol alto.
  success,

  /// En camino.
  waiting,
}

/// Estado completo de una pantalla o de una sección grande: vacío, error o
/// resultado. Dice qué pasa y qué hacer; nunca es un callejón sin salida.
class StateView extends StatelessWidget {
  const StateView({
    required this.title,
    required this.message,
    super.key,
    this.mood = StateMood.empty,
    this.actionLabel,
    this.busyLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.extra,
  });

  final String title;
  final String message;
  final StateMood mood;
  final String? actionLabel;

  /// Mientras la acción está en curso ("Cargando…").
  final String? busyLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  /// Contenido propio entre el mensaje y los botones (un resumen).
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MoodArt(mood),
        const SizedBox(height: AppSpace.lg),
        Padding(
          padding: AppSpace.side,
          child: Semantics(
            header: true,
            // Muchas veces reemplaza lo que había ("Revisa tu correo"): el
            // lector tiene que decirlo sin que nadie toque.
            liveRegion: true,
            child: TitleText(
              title,
              style: AppTypography.title.copyWith(color: c.ink),
            ),
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Padding(
          padding: AppSpace.side,
          child: Text(
            message,
            semanticsLabel: Cop.spokenIn(message),
            style: AppTypography.body.copyWith(color: c.inkMuted),
          ),
        ),
        if (extra != null) ...[const SizedBox(height: AppSpace.lg), extra!],
        if (actionLabel != null) ...[
          const SizedBox(height: AppSpace.lg),
          Padding(
            padding: AppSpace.side,
            child: AppButton(
              label: actionLabel!,
              loading: busyLabel != null,
              loadingLabel: busyLabel ?? '',
              onPressed: onAction,
            ),
          ),
        ],
        if (secondaryLabel != null) ...[
          const SizedBox(height: AppSpace.xs),
          Padding(
            padding: AppSpace.side,
            child: AppButton.text(
              label: secondaryLabel!,
              onPressed: onSecondary,
              expand: true,
            ),
          ),
        ],
      ],
    );
  }
}

/// Paisaje del estado. En un éxito el sol sube al aparecer: es el único
/// momento en que se mueve.
class _MoodArt extends StatelessWidget {
  const _MoodArt(this.mood);

  final StateMood mood;

  @override
  Widget build(BuildContext context) {
    final level = switch (mood) {
      StateMood.empty || StateMood.nothing => 0.24,
      StateMood.waiting => 0.36,
      StateMood.success => 0.6,
      StateMood.error => 0.0,
    };
    final showSun = mood != StateMood.error;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: mood == StateMood.success ? 0.1 : level, end: level),
      duration: AppMotion.of(context, AppMotion.reveal),
      curve: AppMotion.enter,
      builder: (context, v, _) => Landscape(sunLevel: v, showSun: showSun),
    );
  }
}

/// Mensaje breve dentro de una sección sin contenido.
class SectionNote extends StatelessWidget {
  const SectionNote(this.text, {super.key, this.padding = AppSpace.side});

  final String text;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding.copyWith(top: AppSpace.xs, bottom: AppSpace.xs),
    child: Text(
      text,
      semanticsLabel: Cop.spokenIn(text),
      style: AppTypography.body.copyWith(color: context.colors.inkMuted),
    ),
  );
}

/// Bloque de carga con un pulso suave (quieto si se reduce el movimiento).
class Skeleton extends StatefulWidget {
  const Skeleton({
    super.key,
    this.width = double.infinity,
    this.height = 16,
    this.circle = false,
    this.onSky = false,
  });

  final double width;
  final double height;
  final bool circle;
  final bool onSky;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AppMotion.pulse,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (from, to) = widget.onSky
        ? (c.skySoft, Color.lerp(c.skySoft, c.sky, 0.6)!)
        // Del más oscuro al más claro: en un fondo agrupado el claro casi no
        // se distingue, y con el movimiento reducido se queda en el primero.
        : (c.softPressed, c.soft);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Container(
          width: widget.circle ? widget.height : widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(from, to, _c.value),
            shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
          ),
        ),
      ),
    );
  }
}

/// Desde cuándo una carga ya no es normal y hay que decirlo.
const Duration slowAfter = Duration(seconds: 8);

/// Avisa cuando algo pasa de [slowAfter].
mixin _NoticesSlowness<W extends StatefulWidget> on State<W> {
  Timer? _timer;
  bool slow = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(slowAfter, () => setState(() => slow = true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Arma otra cosa cuando una carga ya no es normal: un "Cargando…" en una fila
/// no se puede quedar así para siempre.
class WhenSlow extends StatefulWidget {
  const WhenSlow({required this.builder, super.key});

  final Widget Function(BuildContext context, {required bool slow}) builder;

  @override
  State<WhenSlow> createState() => _WhenSlowState();
}

class _WhenSlowState extends State<WhenSlow> with _NoticesSlowness<WhenSlow> {
  @override
  Widget build(BuildContext context) => widget.builder(context, slow: slow);
}

/// Dice que una carga está tardando y deja volver a pedirla. Mientras es normal
/// no ocupa nada.
///
/// Sin [onRetry] vuelve a pedir todo lo que no ha llegado: nadie se queda
/// mirando una carga sin salida porque a la pantalla se le olvidó decir cómo.
class SlowLoad extends StatefulWidget {
  const SlowLoad({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  State<SlowLoad> createState() => _SlowLoadState();
}

class _SlowLoadState extends State<SlowLoad> with _NoticesSlowness<SlowLoad> {
  /// Tocó "Reintentar": el botón lo muestra, y vuelve si sigue sin llegar.
  bool _asked = false;

  void _retry() {
    setState(() => _asked = true);
    _timer = Timer(slowAfter, () => setState(() => _asked = false));
    (widget.onRetry ?? _askAgain)();
  }

  void _askAgain() {
    final container = ProviderScope.containerOf(context, listen: false);
    for (final active in container.allProviders().toList()) {
      final source = active.provider;
      if (source is! StreamProvider && source is! FutureProvider) continue;
      if (container.read<Object?>(source) case AsyncValue(hasValue: false)) {
        container.invalidate(source);
      }
    }
  }

  @override
  Widget build(BuildContext context) => !slow
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: SectionNote(
                'Está tardando más de lo normal. Puede ser tu internet.',
                padding: AppSpace.side.copyWith(top: AppSpace.md),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpace.gutter - AppSpace.sm,
              ),
              child: MergeSemantics(
                child: Semantics(
                  liveRegion: _asked,
                  child: AppButton.text(
                    label: _asked ? 'Cargando…' : 'Reintentar',
                    onPressed: _asked ? null : _retry,
                  ),
                ),
              ),
            ),
          ],
        );
}

/// Filas de carga con la forma de las filas reales. Si tardan de más, lo dicen
/// y dejan volver a pedir (ver [SlowLoad]).
class SkeletonRows extends StatelessWidget {
  const SkeletonRows({super.key, this.count = 4, this.onRetry});

  final int count;

  /// Por defecto, vuelve a pedir lo que no ha llegado.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SlowLoad(onRetry: onRetry),
      for (var i = 0; i < count; i++)
        SizedBox(
          height: AppSize.row,
          child: Padding(
            padding: AppSpace.side,
            child: Row(
              children: [
                const Skeleton(height: AppSize.leading, circle: true),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpace.xs,
                    children: [
                      // Largos distintos: se lee como texto, no como tabla.
                      Skeleton(width: i.isEven ? 148 : 112, height: 14),
                      Skeleton(width: i.isEven ? 92 : 120, height: 12),
                    ],
                  ),
                ),
                const Skeleton(width: 72, height: 14),
              ],
            ),
          ),
        ),
    ],
  );
}

/// Filas de carga bajo una cabecera, que dicen qué se está cargando.
class LoadingRows extends StatelessWidget {
  const LoadingRows({super.key, this.what, this.count = 4, this.onRetry});

  /// "tus cuentas". Dentro de un `AsyncView` no hace falta: él ya lo dice.
  final String? what;
  final int count;

  /// Por defecto, vuelve a pedir lo que no ha llegado.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final rows = Padding(
      padding: const EdgeInsets.only(top: AppSpace.lg),
      child: SkeletonRows(count: count, onRetry: onRetry),
    );
    return what == null
        ? rows
        : Semantics(label: 'Cargando $what', liveRegion: true, child: rows);
  }
}

/// Espera de una operación con el banco ("Conectando…"): qué pasa y cuánto
/// puede tardar. Si tarda de más, lo dice y ofrece [onGiveUp]: nadie se queda
/// encerrado en una espera.
class BusyView extends StatefulWidget {
  const BusyView({required this.title, super.key, this.message, this.onGiveUp});

  final String title;
  final String? message;

  /// Deja de esperar. `null` si no se puede (una plata que ya se mueve).
  final VoidCallback? onGiveUp;

  @override
  State<BusyView> createState() => _BusyViewState();
}

class _BusyViewState extends State<BusyView> with _NoticesSlowness<BusyView> {
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final message = slow
        ? 'Está tardando más de lo normal. Puede ser tu internet o el banco.'
        : widget.message;
    final onGiveUp = widget.onGiveUp;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              label: [widget.title, ?message].join('. '),
              excludeSemantics: true,
              child: Column(
                children: [
                  SizedBox.square(
                    dimension: AppSize.button,
                    child: CircularProgressIndicator(
                      strokeWidth: 4,
                      color: c.sun,
                      backgroundColor: c.soft,
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: AppTypography.heading.copyWith(color: c.ink),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: AppTypography.body.copyWith(color: c.inkMuted),
                    ),
                  ],
                ],
              ),
            ),
            if (slow && onGiveUp != null) ...[
              const SizedBox(height: AppSpace.lg),
              AppButton.secondary(
                label: 'Dejar de esperar',
                onPressed: onGiveUp,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
