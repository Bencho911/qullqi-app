import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/widgets/goal_landscape.dart';

/// Se completó una meta: el último escalón llega a la línea, el sol sube y se
/// queda arriba.
///
/// Pasa una sola vez, al completarla. Tocar el dibujo lo termina de una, y con
/// movimiento reducido aparece ya completo: lo que se ve al final es lo mismo.
class GoalCelebration extends ConsumerStatefulWidget {
  const GoalCelebration({required this.before, required this.after, super.key});

  /// La meta justo antes y justo después de lo último que se separó.
  final Goal before;
  final Goal after;

  @override
  ConsumerState<GoalCelebration> createState() => _GoalCelebrationState();
}

class _GoalCelebrationState extends ConsumerState<GoalCelebration>
    with TickerProviderStateMixin {
  /// El escalón que faltaba.
  late final AnimationController _climb = AnimationController(
    vsync: this,
    duration: AppMotion.reveal,
  );

  /// El sol: un resorte con rebote leve, de 0 (en el último escalón) a 1
  /// (arriba).
  late final AnimationController _sun = AnimationController.unbounded(
    vsync: this,
  );
  bool _started = false;

  /// Parte del primer movimiento en que el sol despega: antes tiene que verse
  /// que el escalón llegó a la línea.
  static const double _takeOff = 0.4;

  @override
  void initState() {
    super.initState();
    _climb.addListener(_launch);
  }

  void _launch() {
    if (_climb.value < _takeOff) return;
    _climb.removeListener(_launch);
    _sun.animateWith(SpringSimulation(AppMotion.celebrate, 0, 1, 0));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    Haptics.success();
    if (AppMotion.reduced(context)) {
      _finish();
      return;
    }
    _climb.forward();
  }

  void _finish() {
    _climb
      ..removeListener(_launch)
      ..value = 1;
    _sun
      ..stop()
      ..value = 1;
  }

  @override
  void dispose() {
    _climb.dispose();
    _sun.dispose();
    super.dispose();
  }

  /// "en 6 meses": cuánto tomó, como lo diría la persona.
  static String? _took(Goal g, DateTime now) {
    final first = g.contributions
        .map((c) => c.date)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final days = daysBetween(first, now);
    if (days < 1) return null;
    if (days < 30) return days == 1 ? 'en 1 día' : 'en $days días';
    return 'en ${Dates.span((days / 30.4).round())}';
  }

  static double _heightOf(BuildContext context, Text text, double width) {
    final painter = TextPainter(
      text: TextSpan(text: text.data, style: text.style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = widget.after;
    final now = ref.watch(nowProvider);
    final took = _took(g, now);
    final art = GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Solo adelanta el dibujo: para el lector no hay nada que activar.
      excludeFromSemantics: true,
      onTap: _finish,
      child: _Sunrise(
        before: widget.before,
        after: g,
        now: now,
        climb: _climb,
        sun: _sun,
      ),
    );
    final title = Text(
      'Completaste ${g.name}',
      style: AppTypography.title.copyWith(color: c.ink),
    );
    final message = Text(
      '${['Separaste ${Cop.format(g.saved)}', ?took].join(' ')}. Te lo '
      'ganaste.',
      style: AppTypography.body.copyWith(color: c.inkMuted),
    );
    const around = EdgeInsets.fromLTRB(
      AppSpace.gutter,
      AppSpace.lg,
      AppSpace.gutter,
      AppSpace.md,
    );
    final words = Padding(
      padding: around,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, liveRegion: true, child: title),
          const SizedBox(height: AppSpace.xs),
          message,
        ],
      ),
    );
    final actions = ActionBar(
      primary: AppButton(
        label: 'Ver mi meta',
        onPressed: () {
          final nav = Navigator.of(context);
          if (nav.canPop()) {
            nav.pop();
          } else {
            context.go(Routes.goals);
          }
        },
      ),
      secondary: AppButton.text(
        label: 'Crear otra meta',
        expand: true,
        onPressed: () => context.pushReplacement(Routes.newGoal),
      ),
    );

    final size = MediaQuery.sizeOf(context);
    // En horizontal el amanecer va al lado: arriba no cabría.
    if (size.height < 480 && size.width > size.height) {
      return Scaffold(
        backgroundColor: c.page,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: art),
            Expanded(
              // La cámara queda del lado del dibujo: aquí no estorba.
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      Expanded(child: SingleChildScrollView(child: words)),
                      actions,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: c.page,
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // El dibujo toma todo lo que dejan los textos. Si la letra es
                // tan grande que casi no deja, la pantalla se desliza.
                final width =
                    math.min(box.maxWidth, AppSize.contentMax) -
                    around.horizontal;
                final text =
                    _heightOf(context, title, width) +
                    _heightOf(context, message, width) +
                    AppSpace.xs +
                    around.vertical;
                final height = math.max(
                  math.min(box.maxHeight * 0.45, 260),
                  box.maxHeight - text,
                );
                return SingleChildScrollView(
                  child: Column(
                    children: [
                      SizedBox(height: height.toDouble(), child: art),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSize.contentMax,
                        ),
                        child: words,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions,
        ],
      ),
    );
  }
}

/// El amanecer: los escalones de la persona, la línea de la meta y el sol que
/// sube con su luz.
class _Sunrise extends StatelessWidget {
  const _Sunrise({
    required this.before,
    required this.after,
    required this.now,
    required this.climb,
    required this.sun,
  });

  final Goal before;
  final Goal after;
  final DateTime now;
  final Animation<double> climb;
  final Animation<double> sun;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: ColoredBox(
        color: c.sky,
        child: LayoutBuilder(
          builder: (context, box) {
            final safe = MediaQuery.paddingOf(context).top;
            final height = box.maxHeight;
            final radius = (height * 0.12).clamp(24.0, 56.0);
            // Arriba, el cielo donde se queda el sol; abajo, los escalones.
            final headroom = safe + (height - safe) * 0.52;
            final plot = height - headroom;
            final high = safe + radius * 2;
            // Altura final del sol, en la escala de los escalones.
            final top = 1 + (headroom - high) / plot;
            return AnimatedBuilder(
              animation: Listenable.merge([climb, sun]),
              builder: (context, _) {
                final step = AppMotion.enter.transform(climb.value);
                final level =
                    before.ratio + (after.ratio - before.ratio) * step;
                // Sale del último escalón y se va hacia el centro, en arco.
                final sunLevel = level + (top - level) * sun.value;
                final sunX = _from + (_to - _from) * sun.value;
                return Stack(
                  children: [
                    CustomPaint(
                      size: Size(box.maxWidth, height),
                      painter: _LightPainter(
                        center: Offset(
                          box.maxWidth * sunX,
                          headroom + plot * (1 - sunLevel),
                        ),
                        radius: radius,
                        // La luz se abre a medida que sube.
                        open: sun.value.clamp(0, 1.2),
                        // Sobre el fondo y no sobre el cielo: naranja con azul
                        // da un gris sucio.
                        near: Color.lerp(c.page, c.sun, 0.32)!,
                        far: Color.lerp(c.page, c.sun, 0.12)!,
                      ),
                    ),
                    GoalScene(
                      goal: after,
                      now: now,
                      height: height,
                      headroom: headroom,
                      level: level,
                      sunLevel: sunLevel,
                      sunX: sunX,
                      sunRadius: radius,
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// Dónde está el sol al salir y al llegar, de izquierda a derecha.
  static const double _from = 0.84;
  static const double _to = 0.64;
}

/// La luz alrededor del sol: dos discos planos, como el resto del dibujo.
class _LightPainter extends CustomPainter {
  _LightPainter({
    required this.center,
    required this.radius,
    required this.open,
    required this.near,
    required this.far,
  });

  final Offset center;
  final double radius;

  /// De 0 (sin luz) a 1 (abierta del todo).
  final double open;
  final Color near;
  final Color far;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final (reach, color) in [(3.4, far), (2.0, near)]) {
      canvas.drawCircle(
        center,
        radius * (1 + (reach - 1) * open),
        _paint..color = color.withValues(alpha: open.clamp(0, 1)),
      );
    }
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      old.center != center ||
      old.open != open ||
      old.near != near ||
      old.far != far;
}
