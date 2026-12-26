import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/landscape.dart';
import 'package:inti/core/widgets/page_bleed.dart';
import 'package:inti/features/home/domain/horizon.dart';

/// Radio del sol y margen para que nunca toque los bordes.
const double _sunRadius = 28;
const double _startInset = 40;
const double _endInset = 56;

/// El disponible dibujado: cada terraza es un pago (su ancho son los días que
/// faltan y su alto, el monto) y la tierra es lo que queda para gastar. El
/// sol se apoya en esa línea; si no alcanza la plata, se pone.
///
/// Al arrastrar, el sol recorre los próximos días y [onDay] avisa cuál. Al
/// soltar vuelve al final. Para el lector de pantalla es un deslizador que
/// salta de pago en pago.
class HorizonChart extends StatefulWidget {
  const HorizonChart({
    required this.horizon,
    required this.day,
    required this.onDay,
    super.key,
    this.height = 176,
  });

  final Horizon horizon;

  /// Día donde está el sol. En reposo, [Horizon.days].
  final int day;

  /// El día bajo el dedo; al soltar, [Horizon.days].
  final ValueChanged<int> onDay;
  final double height;

  @override
  State<HorizonChart> createState() => _HorizonChartState();
}

class _HorizonChartState extends State<HorizonChart>
    with TickerProviderStateMixin {
  /// Entrada: una sola vez, al ver el dato por primera vez.
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: AppMotion.reveal,
  );

  /// Los nombres llegan cuando su bloque ya está: antes flotarían en el cielo.
  late final CurvedAnimation _labelsIn = CurvedAnimation(
    parent: _reveal,
    curve: const Interval(0.6, 1),
  );

  /// Posición del sol en días. Sigue al dedo y vuelve con un resorte.
  late final AnimationController _sun = AnimationController.unbounded(
    vsync: this,
    value: widget.horizon.days.toDouble(),
  );
  bool _dragging = false;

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
  void didUpdateWidget(HorizonChart old) {
    super.didUpdateWidget(old);
    if (!_dragging && old.day != widget.day) _moveSun(widget.day.toDouble());
  }

  @override
  void dispose() {
    _labelsIn.dispose();
    _reveal.dispose();
    _sun.dispose();
    super.dispose();
  }

  void _moveSun(double day, {double velocity = 0}) {
    if (AppMotion.reduced(context)) {
      _sun.value = day;
      return;
    }
    _sun.animateWith(
      SpringSimulation(AppMotion.settle, _sun.value, day, velocity),
    );
  }

  double _dayAt(double dx, double width) =>
      ((dx - _startInset) /
              (width - _startInset - _endInset) *
              widget.horizon.days)
          .clamp(0, widget.horizon.days)
          .toDouble();

  void _drag(double dx, double width) {
    final day = _dayAt(dx, width);
    _sun.value = day;
    final whole = day.round();
    if (whole == widget.day) return;
    // Un toque al cruzar cada pago: se siente dónde baja la plata.
    final h = widget.horizon;
    if (h.leftOn(whole) != h.leftOn(widget.day)) Haptics.select();
    widget.onDay(whole);
  }

  void _release(double velocity) {
    _dragging = false;
    final days = widget.horizon.days;
    _moveSun(days.toDouble(), velocity: velocity);
    widget.onDay(days);
  }

  /// Salta al pago anterior o siguiente (lector de pantalla).
  void _jump({required bool forward}) {
    final h = widget.horizon;
    final stops = {0, for (final s in h.steps) s.day, h.days}.toList()..sort();
    final next = forward
        ? stops.where((d) => d > widget.day).firstOrNull
        : stops.where((d) => d < widget.day).lastOrNull;
    if (next != null) widget.onDay(next);
  }

  String _spoken(int day) {
    final h = widget.horizon;
    final left = Cop.spoken(h.leftOn(day));
    if (day >= h.days) return 'En ${h.days} días te quedan $left';
    final paid = h.lastOn(day);
    final when = day == 0 ? 'Hoy' : 'El ${Dates.dayMonth(h.dateOf(day))}';
    return '$when te quedan $left'
        '${paid == null ? '' : ', después de ${paid.payment.title}'}';
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.horizon;
    return Semantics(
      container: true,
      slider: true,
      label: 'Cómo baja tu plata con cada pago',
      value: _spoken(widget.day),
      increasedValue: widget.day >= h.days ? null : 'Siguiente pago',
      decreasedValue: widget.day <= 0 ? null : 'Pago anterior',
      onIncrease: widget.day >= h.days ? null : () => _jump(forward: true),
      onDecrease: widget.day <= 0 ? null : () => _jump(forward: false),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) {
              _dragging = true;
              _drag(d.localPosition.dx, width);
            },
            onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, width),
            onHorizontalDragEnd: (d) => _release(
              (d.primaryVelocity ?? 0) /
                  (width - _startInset - _endInset) *
                  h.days,
            ),
            onHorizontalDragCancel: () {
              if (_dragging) _release(0);
            },
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: Listenable.merge([_reveal, _sun]),
                builder: (context, labels) => CustomPaint(
                  size: Size(width, widget.height + _sunRadius),
                  painter: LandscapePainter(_scene(context, width)),
                  child: labels,
                ),
                child: SizedBox(
                  width: width,
                  height: widget.height + _sunRadius,
                  child: FadeTransition(
                    opacity: _labelsIn,
                    child: _Labels(
                      horizon: h,
                      visible: widget.day >= h.days,
                      plot: widget.height,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  LandscapeScene _scene(BuildContext context, double width) {
    final c = context.colors;
    final h = widget.horizon;
    final end = h.end;
    double level(num money) => _levelOf(h, money);
    double x(num day) => _xOf(h, day, width);

    final day = _sun.value.clamp(0.0, h.days.toDouble());
    // Entre dos días el sol baja de forma continua, no a saltos.
    final from = h.leftOn(day.floor());
    final to = h.leftOn(day.ceil());
    final sunMoney = from + (to - from) * (day - day.floorToDouble());

    final zero = level(0);
    return LandscapeScene(
      sun: c.sun,
      sunX: x(day),
      sunLevel: level(sunMoney),
      sunRadius: _sunRadius,
      ground: c.ground,
      groundLevel: end > 0 ? level(end) : 0,
      zeroLevel: zero,
      below: c.dangerSoft,
      headroom: _sunRadius,
      reveal: AppMotion.enter.transform(_reveal.value),
      bleed: PageBleed.of(context),
      terraces: [
        for (final (i, s) in h.steps.indexed) ...[
          if (s.before > 0)
            Terrace(
              reach: x(s.day),
              top: level(s.before),
              bottom: level(math.max(0, s.after)),
              color: s.overdue(h.now)
                  ? c.danger
                  : c.terraces[i % c.terraces.length],
            ),
          if (s.after < 0)
            Terrace(
              reach: x(s.day),
              top: level(math.min(0, s.before)),
              bottom: level(s.after),
              color: c.deficit,
            ),
        ],
      ],
    );
  }
}

/// Altura de una cantidad de plata: 0 abajo, 1 arriba.
double _levelOf(Horizon h, num money) {
  final lowest = math.min(0, h.end);
  final highest = math.max(math.max(h.start, h.end), lowest + 1);
  return (money - lowest) / (highest - lowest);
}

/// Posición de un día, como fracción del ancho.
double _xOf(Horizon h, num day, double width) =>
    (_startInset + day / h.days * (width - _startInset - _endInset)) / width;

/// Nombres de los pagos más grandes, junto a su bloque: dicen qué es el
/// dibujo sin una leyenda. Se retiran mientras el sol se mueve y con texto
/// grande, donde no caben (la lista de abajo dice lo mismo).
class _Labels extends StatelessWidget {
  const _Labels({
    required this.horizon,
    required this.visible,
    required this.plot,
  });

  final Horizon horizon;
  final bool visible;

  /// Alto del dibujo, sin el aire del sol.
  final double plot;

  static const double _line = 16;
  static const int _max = 3;

  @override
  Widget build(BuildContext context) {
    if (isLargeText(context)) return const SizedBox.shrink();
    final style = AppTypography.micro.copyWith(
      color: context.colors.onSkyMuted,
    );
    return ExcludeSemantics(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: AppMotion.of(context, AppMotion.fast),
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            // Hasta donde empieza el sol en reposo.
            final limit = width - _endInset - _sunRadius - AppSpace.xs;
            final big =
                horizon.steps
                    .where((s) => s.before > 0 && s.after >= 0)
                    .map(
                      (s) => (
                        step: s,
                        left: _xOf(horizon, s.day, width) * width + 6,
                        top:
                            _sunRadius +
                            plot * (1 - _levelOf(horizon, s.before)),
                        height:
                            plot *
                            (_levelOf(horizon, s.before) -
                                _levelOf(horizon, s.after)),
                      ),
                    )
                    .where((b) => b.height >= _line && limit - b.left >= 72)
                    .toList()
                  ..sort((a, b) => b.height.compareTo(a.height));
            return Stack(
              children: [
                for (final b in big.take(_max))
                  Positioned(
                    left: b.left,
                    top: b.top + (b.height - _line) / 2,
                    width: limit - b.left,
                    child: Text(
                      b.step.payment.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Lo que va dentro de la tierra: el eje (hoy y el último día) y, si hay, el
/// detalle de esa plata libre. Si no alcanza la plata no hay tierra y va
/// sobre el fondo de la pantalla.
class HorizonGround extends StatelessWidget {
  const HorizonGround({required this.horizon, super.key, this.child});

  final Horizon horizon;

  /// Se dibuja con [foregroundOf].
  final Widget? child;

  /// Color del texto en esta franja.
  static Color foregroundOf(BuildContext context, Horizon h) =>
      h.end > 0 ? context.colors.onGround : context.colors.ink;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = AppTypography.micro.copyWith(
      color: foregroundOf(context, horizon),
    );
    return BleedBox(
      color: horizon.end > 0 ? c.ground : c.page,
      overlap: horizon.end > 0 ? 1 : 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpace.gutter,
                // Dentro de la tierra ya hay aire; sin ella, lo pone el eje.
                horizon.end > 0 ? 0 : AppSpace.xs,
                AppSpace.gutter,
                AppSpace.sm,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Hoy', style: style),
                  Text(
                    Dates.dayMonth(horizon.dateOf(horizon.days)),
                    style: style,
                  ),
                ],
              ),
            ),
          ),
          ?child,
        ],
      ),
    );
  }
}
