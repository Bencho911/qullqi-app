import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/page.dart';

/// Un cuadro del amanecer: dónde van los escalones y el sol. Las alturas van
/// de 0 (abajo) a 1 (la línea que se completó).
@immutable
class SunriseFrame {
  const SunriseFrame({
    required this.height,
    required this.headroom,
    required this.level,
    required this.sunLevel,
    required this.sunX,
    required this.sunRadius,
  });

  /// Alto del dibujo, con el cielo que queda sobre la línea ([headroom]).
  final double height;
  final double headroom;

  /// Hasta dónde han subido los escalones.
  final double level;
  final double sunLevel;

  /// Dónde está el sol, de izquierda (0) a derecha (1).
  final double sunX;
  final double sunRadius;
}

/// Se completó algo grande: el último escalón llega a la línea, el sol sube y
/// se queda arriba.
///
/// Pasa una sola vez, al completarlo. Tocar el dibujo lo termina de una, y con
/// movimiento reducido aparece ya completo: lo que se ve al final es lo mismo.
class Celebration extends StatefulWidget {
  const Celebration({
    required this.from,
    required this.scene,
    required this.title,
    required this.message,
    required this.actions,
    super.key,
  });

  /// Cuánto iba justo antes de completarse, de 0 a 1.
  final double from;

  /// Dibuja los escalones y el sol en cada cuadro. El cielo y la luz ya están.
  final Widget Function(SunriseFrame frame) scene;
  final String title;
  final String message;

  /// Un `ActionBar` con las salidas.
  final Widget actions;

  @override
  State<Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<Celebration>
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
    _sun.animateWith(
      SpringSimulation(AppMotion.celebrate, 0, 1, 0, snapToEnd: true),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    Haptics.success();
    if (AppMotion.reduced(context)) {
      _finish();
    } else {
      _climb.forward();
    }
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

  static double _heightOf(
    BuildContext context,
    String text,
    TextStyle style,
    double width,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final art = GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Solo adelanta el dibujo: para el lector no hay nada que activar.
      excludeFromSemantics: true,
      onTap: _finish,
      child: _Sunrise(
        from: widget.from,
        scene: widget.scene,
        climb: _climb,
        sun: _sun,
      ),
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
          Semantics(
            header: true,
            liveRegion: true,
            child: TitleText(
              widget.title,
              style: AppTypography.title.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            widget.message,
            semanticsLabel: Cop.spokenIn(widget.message),
            style: AppTypography.body.copyWith(color: c.inkMuted),
          ),
        ],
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
                      widget.actions,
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
                    _heightOf(
                      context,
                      widget.title,
                      AppTypography.title,
                      width,
                    ) +
                    _heightOf(
                      context,
                      widget.message,
                      AppTypography.body,
                      width,
                    ) +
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
          widget.actions,
        ],
      ),
    );
  }
}

/// El cielo, el sol que sube con su luz y, encima, los escalones.
class _Sunrise extends StatelessWidget {
  const _Sunrise({
    required this.from,
    required this.scene,
    required this.climb,
    required this.sun,
  });

  final double from;
  final Widget Function(SunriseFrame frame) scene;
  final Animation<double> climb;
  final Animation<double> sun;

  /// Dónde está el sol al salir y al llegar, de izquierda a derecha.
  static const double _startX = 0.84;
  static const double _endX = 0.64;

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
                final level = from + (1 - from) * step;
                // Sale del último escalón y se va hacia el centro, en arco.
                final sunLevel = level + (top - level) * sun.value;
                final sunX = _startX + (_endX - _startX) * sun.value;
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
                    scene(
                      SunriseFrame(
                        height: height,
                        headroom: headroom,
                        level: level,
                        sunLevel: sunLevel,
                        sunX: sunX,
                        sunRadius: radius,
                      ),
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
      old.radius != radius ||
      old.open != open ||
      old.near != near ||
      old.far != far;
}
