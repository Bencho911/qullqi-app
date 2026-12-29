import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Encabezado de las pantallas de acceso: qué se pide, sobre el cielo.
///
/// En el registro ([step]) el paisaje es el avance: cada paso terminado deja
/// una terraza y el sol marca por dónde vas. Al entrar con una cuenta que ya
/// existe, el paisaje está completo.
class AccessHeader extends StatelessWidget {
  const AccessHeader({
    required this.title,
    required this.message,
    super.key,
    this.spoken,
    this.step,
  });

  /// Pasos del registro: datos, celular, código y PIN.
  static const int steps = 4;

  /// "Paso 2 de 4".
  static String stepLabel(int step) => 'Paso $step de $steps';

  final String title;
  final String message;

  /// [message] para el lector de pantalla, si escrito se oye mal.
  final String? spoken;
  final int? step;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppSpace.side,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (step != null)
                Text(
                  stepLabel(step!),
                  style: AppTypography.label.copyWith(color: c.onSkyMuted),
                ),
              Semantics(
                header: true,
                child: TitleText(
                  title,
                  style: AppTypography.title.copyWith(color: c.ink),
                ),
              ),
              const SizedBox(height: AppSpace.xxs),
              Text(
                message,
                semanticsLabel: spoken,
                style: AppTypography.body.copyWith(color: c.onSkyMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        _Horizon(step: step),
      ],
    );
  }
}

class _Horizon extends StatelessWidget {
  const _Horizon({this.step});

  final int? step;

  static const double _height = 52;
  static const double _ground = 0.12;
  static const double _layer = 0.2;

  /// Centro de un paso, como fracción del ancho.
  static double _x(num step) => (step - 0.5) / AccessHeader.steps;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final at = step ?? AccessHeader.steps;
    final done = at - 1;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        // Al llegar a un paso el sol avanza desde el anterior.
        tween: Tween(begin: _x(step == null ? at : at - 1), end: _x(at)),
        duration: AppMotion.of(context, AppMotion.reveal),
        curve: AppMotion.enter,
        builder: (context, sunX, _) => CustomPaint(
          size: const Size(double.infinity, _height),
          painter: LandscapePainter(
            LandscapeScene(
              sun: c.sun,
              sunX: sunX,
              sunLevel: step == null ? 0.62 : _ground + 0.12,
              sunRadius: _height * 0.3,
              ground: c.ground,
              groundLevel: _ground,
              bleed: PageBleed.of(context),
              terraces: [
                for (var i = 1; i <= done; i++)
                  Terrace(
                    reach: i / AccessHeader.steps,
                    bottom: _ground + (done - i) * _layer,
                    top: _ground + (done - i + 1) * _layer,
                    color: c.terraces[(i - 1) % c.terraces.length],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
