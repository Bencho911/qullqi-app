import 'package:flutter/material.dart';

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

  /// No se encontró o no aplica: cielo sin sol.
  nothing,

  /// Algo falló: el sol se escondió.
  error,

  /// Quedó hecho: sol alto.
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
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.extra,
  });

  final String title;
  final String message;
  final StateMood mood;
  final String? actionLabel;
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
            child: AppButton(label: actionLabel!, onPressed: onAction),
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
      StateMood.empty => 0.24,
      StateMood.waiting => 0.36,
      StateMood.success => 0.6,
      StateMood.error || StateMood.nothing => 0.0,
    };
    final showSun = mood != StateMood.error && mood != StateMood.nothing;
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
        : (c.soft, c.softPressed);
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

/// Filas de carga con la forma de las filas reales.
class SkeletonRows extends StatelessWidget {
  const SkeletonRows({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) => Column(
    children: [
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

/// Espera de una operación con el banco ("Conectando…"): qué pasa y cuánto
/// puede tardar.
class BusyView extends StatelessWidget {
  const BusyView({required this.title, super.key, this.message});

  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      label: [title, ?message].join('. '),
      excludeSemantics: true,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.gutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                title,
                textAlign: TextAlign.center,
                style: AppTypography.heading.copyWith(color: c.ink),
              ),
              if (message != null) ...[
                const SizedBox(height: AppSpace.xs),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(color: c.inkMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
