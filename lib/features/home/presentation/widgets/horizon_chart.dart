import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/focus_ring.dart';
import 'package:inti/core/widgets/landscape.dart';
import 'package:inti/core/widgets/page_bleed.dart';
import 'package:inti/features/home/data/horizon_hint.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/domain/money_summary.dart';

/// Radio del sol y margen para que nunca toque los bordes.
const double _sunRadius = 28;
const double _startInset = 40;
const double _endInset = 56;

/// El disponible dibujado: cada terraza es un pago (su ancho son los días que
/// faltan y su alto, el monto) y la tierra es lo que queda para gastar. El
/// sol se apoya en esa línea; si no alcanza la plata, se esconde.
///
/// Se toca, se sostiene o se arrastra, y con el teclado las flechas van de pago
/// en pago: el sol recorre los próximos días y [onDay] avisa cuál. Después
/// vuelve solo al final, porque en reposo la pantalla dice siempre el
/// disponible. Para el lector de pantalla es un deslizador que salta de pago en
/// pago.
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

  /// El día que se está mirando; al terminar, [Horizon.days].
  final ValueChanged<int> onDay;
  final double height;

  /// Cuánto se queda el sol donde se tocó: lo que toma leer la cifra y su
  /// frase.
  static const Duration linger = Duration(seconds: 4);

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

  /// Hay un dedo llevando el sol.
  bool _held = false;

  /// Después de un toque, cuándo vuelve el sol.
  Timer? _comeBack;
  bool _focused = false;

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
    if (!_held && old.day != widget.day) _moveSun(widget.day.toDouble());
  }

  @override
  void deactivate() {
    // Salir de la pantalla con el dedo puesto cancela el gesto cuando ya no se
    // puede mover nada.
    _held = false;
    super.deactivate();
  }

  @override
  void dispose() {
    _comeBack?.cancel();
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

  /// Avisa el día que se mira, con un toque al cruzar cada pago: se siente
  /// dónde baja la plata.
  void _look(int day) {
    if (day == widget.day) return;
    final h = widget.horizon;
    if (h.leftOn(day) != h.leftOn(widget.day)) Haptics.select();
    widget.onDay(day);
  }

  void _follow(double dx, double width) {
    _comeBack?.cancel();
    _held = true;
    final day = _dayAt(dx, width);
    _sun.value = day;
    _look(day.round());
  }

  void _release([double velocity = 0]) {
    if (!_held) return;
    _held = false;
    final days = widget.horizon.days;
    _moveSun(days.toDouble(), velocity: velocity);
    widget.onDay(days);
  }

  /// Un toque lleva el sol hasta ahí y lo deja un momento: al levantar el dedo
  /// todavía no se ha leído nada.
  void _tap(double dx, double width) {
    final day = _dayAt(dx, width).round();
    _look(day);
    _comeBack?.cancel();
    if (day < widget.horizon.days) {
      _comeBack = Timer(HorizonChart.linger, _rest);
    }
  }

  void _rest() {
    _comeBack?.cancel();
    if (!mounted || widget.day == widget.horizon.days) return;
    widget.onDay(widget.horizon.days);
  }

  /// El pago anterior o el siguiente, si hay (lector de pantalla y teclado).
  int? _next({required bool forward}) {
    final h = widget.horizon;
    final stops = {0, for (final s in h.steps) s.day, h.days}.toList()..sort();
    return forward
        ? stops.where((d) => d > widget.day).firstOrNull
        : stops.where((d) => d < widget.day).lastOrNull;
  }

  void _jump({required bool forward}) {
    final next = _next(forward: forward);
    if (next != null) widget.onDay(next);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final forward = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight => true,
      LogicalKeyboardKey.arrowLeft => false,
      _ => null,
    };
    // En los extremos la flecha sigue su camino: el foco no queda atrapado.
    if (forward == null || _next(forward: forward) == null) {
      return KeyEventResult.ignored;
    }
    _comeBack?.cancel();
    _jump(forward: forward);
    return KeyEventResult.handled;
  }

  String _spoken(int day) {
    final h = widget.horizon;
    final left = h.leftOn(day);
    String quedan(String when) => left < 0
        ? '$when te faltan ${Cop.spoken(-left)}'
        : '$when te quedan ${Cop.spoken(left)}';
    if (day >= h.days) return quedan('En ${h.days} días');
    final paid = h.lastOn(day)?.payment.title;
    final now = quedan(
      day == 0 ? 'Hoy' : 'El ${Dates.dayMonth(h.dateOf(day))}',
    );
    return paid == null
        ? now
        : '$now, después de ${Cop.spokenIn(paid) ?? paid}';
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
      child: Focus(
        onKeyEvent: _onKey,
        onFocusChange: (on) {
          setState(() => _focused = on);
          if (!on) _rest();
        },
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              // El lector usa el deslizador; estos gestos son para el dedo.
              excludeFromSemantics: true,
              // Al soltar y no al bajar el dedo: aquí empieza muchas veces el
              // gesto de deslizar la página, y el sol no debe saltar.
              onTapUp: (d) => _tap(d.localPosition.dx, width),
              onLongPressStart: (d) => _follow(d.localPosition.dx, width),
              onLongPressMoveUpdate: (d) => _follow(d.localPosition.dx, width),
              onLongPressEnd: (_) => _release(),
              onHorizontalDragStart: (d) => _follow(d.localPosition.dx, width),
              onHorizontalDragUpdate: (d) => _follow(d.localPosition.dx, width),
              onHorizontalDragEnd: (d) => _release(
                (d.primaryVelocity ?? 0) /
                    (width - _startInset - _endInset) *
                    h.days,
              ),
              onHorizontalDragCancel: _release,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: ShapeDecoration(
                  shape: RoundedRectangleBorder(
                    side: _focused
                        ? focusRing(context.colors.ink)
                        : BorderSide.none,
                  ),
                ),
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
              ),
            );
          },
        ),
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
    return LandscapeScene(
      sun: c.sun,
      sunX: x(day),
      sunLevel: _sunLevel(day),
      sunRadius: _sunRadius,
      ground: c.ground,
      groundLevel: end > 0 ? level(end) : 0,
      zeroLevel: level(0),
      below: c.dangerSoft,
      headroom: _sunRadius,
      reveal: AppMotion.enter.transform(_reveal.value),
      bleed: PageBleed.of(context),
      terraces: [
        // Lo que ya falta hoy no se va con ningún pago: va de lado a lado.
        if (h.start < 0)
          Terrace(
            reach: 1 + PageBleed.of(context).right / width,
            top: level(0),
            bottom: level(h.start),
            color: c.deficit,
          ),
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

  /// A qué altura va el sol. Con plata se apoya en ella; sin plata se esconde
  /// entero: medio sol en el horizonte se lee como si todavía quedara algo.
  /// Entre dos días pasa de una altura a otra de forma continua, no a saltos.
  double _sunLevel(double day) {
    final h = widget.horizon;
    double on(int day) {
      final left = h.leftOn(day);
      final level = _levelOf(h, left);
      final hidden = _levelOf(h, 0) - _sunRadius * 1.1 / widget.height;
      return left > 0 ? level : math.min(level, hidden);
    }

    return lerpDouble(on(day.floor()), on(day.ceil()), day - day.floor())!;
  }
}

/// Altura de una cantidad de plata: 0 abajo, 1 arriba. El cero siempre cabe:
/// si quedara por encima, lo que se pinta debajo de él taparía la cifra.
double _levelOf(Horizon h, num money) {
  final lowest = math.min(0, h.end);
  final highest = math.max(math.max(0, h.start), lowest + 1);
  return (money - lowest) / (highest - lowest);
}

/// Posición de un día, como fracción del ancho.
double _xOf(Horizon h, num day, double width) =>
    (_startInset + day / h.days * (width - _startInset - _endInset)) / width;

/// Cómo se llama un pago junto a su bloque: "Papelería El Norte: Insumos de
/// oficina" es "Papelería El Norte" y "IVA de septiembre y octubre" es "IVA".
/// El nombre completo está en la lista de abajo.
String _shortName(UpcomingPayment p) => switch (p.kind) {
  PaymentKind.tax => p.title.split(' de ').first,
  _ => p.title.split(': ').first,
};

/// Nombres de los pagos junto a su bloque: dicen qué es el dibujo sin una
/// leyenda. Lo vencido, siempre, porque es lo urgente; de lo demás, lo más
/// grande. Solo lo que cabe entero. Se retiran mientras el sol se mueve y con
/// texto grande, donde no caben (la lista de abajo dice lo mismo).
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

  static double _widthOf(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    if (isLargeText(context)) return const SizedBox.shrink();
    final c = context.colors;
    final h = horizon;
    final style = AppTypography.micro.copyWith(color: c.onSkyMuted);
    final late = h.steps.where((s) => s.overdue(h.now)).toList();
    return ExcludeSemantics(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: AppMotion.of(context, AppMotion.fast),
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            // Hasta donde empieza el sol en reposo.
            final limit = width - _endInset - _sunRadius - AppSpace.xs;
            bool fits(String text, double left) =>
                left + _widthOf(context, text, style) <= limit;

            final big =
                h.steps
                    .where((s) => s.before > 0 && s.after >= 0)
                    .where((s) => !s.overdue(h.now))
                    .map(
                      (s) => (
                        name: _shortName(s.payment),
                        left: _xOf(h, s.day, width) * width + 6,
                        top: _sunRadius + plot * (1 - _levelOf(h, s.before)),
                        height:
                            plot *
                            (_levelOf(h, s.before) - _levelOf(h, s.after)),
                      ),
                    )
                    .where((b) => b.height >= _line && fits(b.name, b.left))
                    .toList()
                  ..sort((a, b) => b.height.compareTo(a.height));

            // Lo vencido va de primero, arriba, y casi siempre es una franja
            // muy baja: su nombre va encima, sobre el cielo.
            final overdue = late.isEmpty
                ? null
                : [
                    if (late.length == 1)
                      'Vencido: ${_shortName(late.single.payment)}',
                    if (late.length == 1)
                      '1 pago vencido'
                    else
                      '${late.length} pagos vencidos',
                  ].where((t) => fits(t, AppSpace.gutter)).firstOrNull;
            return Stack(
              children: [
                if (overdue != null)
                  Positioned(
                    left: AppSpace.gutter,
                    top: _sunRadius - _line - 3,
                    child: Text(
                      overdue,
                      maxLines: 1,
                      style: style.copyWith(color: c.danger),
                    ),
                  ),
                for (final b in big.take(_max))
                  Positioned(
                    left: b.left,
                    top: b.top + (b.height - _line) / 2,
                    child: Text(b.name, maxLines: 1, style: style),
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
    final color = foregroundOf(context, horizon);
    final style = AppTypography.micro.copyWith(color: color);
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Hoy', style: style),
                      Text(
                        Dates.dayMonth(horizon.dateOf(horizon.days)),
                        style: style,
                      ),
                    ],
                  ),
                  // Sin pagos la plata no baja: no hay días que mirar.
                  if (horizon.steps.isNotEmpty) _Hint(color: color),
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

/// Cómo se usa la gráfica. Nada más lo dice, así que está hasta que se usa una
/// vez. No es para el lector de pantalla, que tiene su deslizador.
class _Hint extends ConsumerWidget {
  const _Hint({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      TweenAnimationBuilder<double>(
        // Al usarla se recoge: lo de abajo sube sin saltar.
        tween: Tween(end: ref.watch(horizonHintProvider) ? 1 : 0),
        duration: AppMotion.of(context, AppMotion.standard),
        curve: AppMotion.enter,
        builder: (context, t, child) => t == 0
            ? const SizedBox.shrink()
            : ClipRect(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: t,
                  child: Opacity(opacity: t, child: child),
                ),
              ),
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Text(
            'Toca o arrastra la gráfica para ver cada día',
            textAlign: TextAlign.center,
            style: AppTypography.small.copyWith(color: color),
          ),
        ),
      );
}
