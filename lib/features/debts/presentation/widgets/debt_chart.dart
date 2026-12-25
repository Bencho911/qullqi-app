import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/debts/domain/debt_plan.dart';

const double _sunRadius = 28;

/// Aire a la derecha del último mes, para que quepa el sol.
const double _endInset = 44;

/// Con más meses que estos, alternar tonos sería ruido.
const int _maxStripes = 18;

/// Lo que debes, bajando mes a mes hasta que el sol toca tierra.
///
/// Las terrazas son tu plan: cada una es un pago, y su base es cero. La línea
/// es lo que pasaría pagando solo el mínimo; lo que queda entre las dos es el
/// tiempo que ganas.
class DebtChart extends StatefulWidget {
  const DebtChart({
    required this.plan,
    required this.minimum,
    required this.planEnd,
    required this.minimumEnd,
    super.key,
    this.height = 128,
  });

  final DebtResult plan;
  final DebtResult minimum;

  /// Cuándo se termina en cada caso ("marzo de 2027").
  final String planEnd;
  final String minimumEnd;
  final double height;

  @override
  State<DebtChart> createState() => _DebtChartState();
}

class _DebtChartState extends State<DebtChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: AppMotion.reveal,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reveal.isCompleted || _reveal.isAnimating) return;
    if (AppMotion.reduced(context)) {
      _reveal.value = 1;
    } else {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  /// Meses que caben en el dibujo. Si el mínimo tarda muchísimo más, su línea
  /// se sale por la derecha: comprimir el plan lo volvería ilegible.
  int get _months =>
      math.min(widget.minimum.months, math.max(12, widget.plan.months * 4));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final months = _months;
    final top = widget.plan.balances.first;
    final labels = !isLargeText(context);
    return Semantics(
      container: true,
      image: true,
      label:
          'Cómo baja lo que debes. Con tu plan terminas en ${widget.planEnd}. '
          'Pagando solo el mínimo, ${widget.minimumEnd}.',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          double x(int month) => month / months * (width - _endInset) / width;
          final size = Size(width, widget.height + _sunRadius);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Al cambiar el pago, el sol viaja al mes en que se termina.
              TweenAnimationBuilder<double>(
                tween: Tween(end: x(widget.plan.months)),
                duration: AppMotion.of(context, AppMotion.standard),
                curve: AppMotion.enter,
                builder: (context, sunX, child) => AnimatedBuilder(
                  animation: _reveal,
                  builder: (context, child) => CustomPaint(
                    size: size,
                    painter: LandscapePainter(
                      LandscapeScene(
                        sun: c.sun,
                        sunX: sunX,
                        sunLevel: 0,
                        sunRadius: _sunRadius,
                        headroom: _sunRadius,
                        reveal: AppMotion.enter.transform(_reveal.value),
                        bleed: PageBleed.of(context),
                        terraces: _terraces(context, top, x),
                      ),
                    ),
                    foregroundPainter: _MinimumPainter(
                      balances: widget.minimum.balances,
                      top: top,
                      months: months,
                      color: c.onSkyMuted,
                      bleed: PageBleed.of(context),
                    ),
                    child: child,
                  ),
                  child: child,
                ),
                child: SizedBox.fromSize(
                  size: size,
                  child: labels ? _minimumLabel(context) : null,
                ),
              ),
              if (labels)
                _MonthAxis(sunAt: x(widget.plan.months), end: widget.planEnd)
              else
                BleedBox(
                  color: c.ground,
                  child: const SizedBox(height: AppSpace.sm, width: 1),
                ),
            ],
          );
        },
      ),
    );
  }

  List<Terrace> _terraces(
    BuildContext context,
    int top,
    double Function(int month) x,
  ) {
    final colors = context.colors.terraces;
    final balances = widget.plan.balances;
    final striped = widget.plan.months <= _maxStripes;
    return [
      for (var m = 1; m < balances.length; m++)
        Terrace(
          reach: x(m),
          top: balances[m - 1] / top,
          bottom: balances[m] / top,
          color: striped ? colors[(m - 1) % colors.length] : colors.first,
        ),
    ];
  }

  /// Nombre de la línea, donde el dibujo deja cielo libre.
  Widget _minimumLabel(BuildContext context) {
    final style = AppTypography.micro.copyWith(
      color: context.colors.onSkyMuted,
    );
    return Align(
      alignment: const Alignment(1, -0.45),
      child: Padding(
        padding: const EdgeInsets.only(right: AppSpace.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('Solo el mínimo', style: style),
            Text(widget.minimumEnd, style: style),
          ],
        ),
      ),
    );
  }
}

/// La escalera de quien paga solo el mínimo: un contorno, porque es lo que
/// pasaría y no lo que se va a hacer.
class _MinimumPainter extends CustomPainter {
  const _MinimumPainter({
    required this.balances,
    required this.top,
    required this.months,
    required this.color,
    required this.bleed,
  });

  final List<int> balances;
  final int top;
  final int months;
  final Color color;
  final EdgeInsets bleed;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = size.height - _sunRadius;
    double x(int m) => m / months * (size.width - _endInset);
    double y(int m) => _sunRadius + plot * (1 - balances[m] / top);
    final right = size.width + bleed.right;
    final path = Path()..moveTo(-bleed.left, y(0));
    for (var m = 1; m < balances.length; m++) {
      path
        ..lineTo(x(m), y(m - 1))
        ..lineTo(x(m), y(m));
      if (x(m) > right) break;
    }
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(-bleed.left, 0, right, size.height))
      ..drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_MinimumPainter old) =>
      !listEquals(old.balances, balances) ||
      old.months != months ||
      old.color != color ||
      old.bleed != bleed;
}

/// La tierra con el eje: hoy y, bajo el sol, el mes en que terminas.
class _MonthAxis extends StatelessWidget {
  const _MonthAxis({required this.sunAt, required this.end});

  /// Fracción del ancho donde está el sol.
  final double sunAt;
  final String end;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = AppTypography.micro.copyWith(color: c.onGround);
    return BleedBox(
      color: c.ground,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.gutter,
          vertical: AppSpace.sm,
        ),
        child: Row(
          children: [
            Text('Hoy', style: style),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              // `Align` lo centra bajo el sol y lo deja dentro del margen.
              child: LayoutBuilder(
                builder: (context, box) => CustomSingleChildLayout(
                  delegate: _UnderSun(
                    x:
                        sunAt * (box.maxWidth + _axisStart(context, style)) -
                        _axisStart(context, style),
                  ),
                  child: Text(end, style: style),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Dónde empieza el espacio libre, después de "Hoy".
  static double _axisStart(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: 'Hoy', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return AppSpace.gutter + width + AppSpace.sm;
  }
}

class _UnderSun extends SingleChildLayoutDelegate {
  const _UnderSun({required this.x});

  final double x;

  @override
  Size getSize(BoxConstraints constraints) =>
      Size(constraints.maxWidth, AppTypography.micro.fontSize! * 4 / 3);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (x - child.width / 2).clamp(0, math.max(0, size.width - child.width)),
    0,
  );

  @override
  bool shouldRelayout(_UnderSun old) => old.x != x;
}
