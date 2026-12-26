import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/focus_ring.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Radio del sol y ancho del último escalón, donde descansa.
const double _sunRadius = 28;
const double _lastStep = 88;

/// Rendija entre escalones: se cuentan aunque suban muy poco.
const double _gap = 2;

/// Un valor en el tiempo, dibujado como terreno: cada escalón es un período y
/// su alto **parte de cero**, así un cambio pequeño se ve pequeño.
///
/// El sol marca el escalón que se está leyendo: en reposo, el último. Al
/// tocar o arrastrar recorre los demás y [onIndex] avisa cuál; al soltar,
/// vuelve. Con un teclado físico lo mueven las flechas, y vuelve al pasar a
/// otro control. Para el lector de pantalla es un deslizador que va de escalón
/// en escalón.
///
/// La base la pone [StepChartGround], justo debajo.
class StepChart extends StatefulWidget {
  const StepChart({
    required this.steps,
    required this.index,
    required this.onIndex,
    required this.label,
    required this.describe,
    super.key,
    this.lower,
    this.height = 128,
  });

  /// Alto de cada escalón, en pesos. Puede ser negativo.
  final List<int> steps;

  /// La parte de abajo de cada escalón, cuando el total tiene dos (lo que
  /// pusiste y lo que rindió).
  final List<int>? lower;

  /// Escalón donde está el sol. En reposo, el último.
  final int index;

  /// El escalón bajo el dedo; al soltar, el último.
  final ValueChanged<int> onIndex;

  /// Qué muestra la gráfica, para el lector de pantalla.
  final String label;

  /// Cómo se lee un escalón: "26 de julio: 21.514.544 pesos".
  final String Function(int index) describe;
  final double height;

  @override
  State<StepChart> createState() => _StepChartState();
}

class _StepChartState extends State<StepChart> with TickerProviderStateMixin {
  /// Entrada: una sola vez, al ver el dato por primera vez.
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: AppMotion.reveal,
  );

  /// Posición del sol en escalones. Sigue al dedo y vuelve con un resorte.
  late final AnimationController _sun = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );
  bool _touching = false;
  bool _dragging = false;
  bool _focused = false;

  int get _last => widget.steps.length - 1;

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
  void didUpdateWidget(StepChart old) {
    super.didUpdateWidget(old);
    if (old.steps.length != widget.steps.length) {
      // Otro período u otro plazo: es otra serie, el sol no viaja.
      _sun
        ..stop()
        ..value = widget.index.toDouble();
    } else if (!_touching && old.index != widget.index) {
      _moveSun(widget.index);
    }
  }

  @override
  void deactivate() {
    // Salir de la pantalla con el dedo puesto cancela el gesto cuando ya no se
    // puede mover nada.
    _touching = false;
    super.deactivate();
  }

  @override
  void dispose() {
    _reveal.dispose();
    _sun.dispose();
    super.dispose();
  }

  void _moveSun(int index) {
    if (AppMotion.reduced(context)) {
      _sun.value = index.toDouble();
      return;
    }
    _sun.animateWith(
      SpringSimulation(AppMotion.settle, _sun.value, index.toDouble(), 0),
    );
  }

  void _touch(double dx, double width) {
    _touching = true;
    final index = _Terrain.indexAt(dx, width, widget.steps.length);
    if (index == widget.index && _sun.value == index) return;
    _moveSun(index);
    if (index == widget.index) return;
    Haptics.select();
    widget.onIndex(index);
  }

  void _release() {
    if (!_touching) return;
    _touching = false;
    _moveSun(_last);
    if (widget.index != _last) widget.onIndex(_last);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final at = widget.index;
    final to = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => at - 1,
      LogicalKeyboardKey.arrowRight => at + 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => _last,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    // En la punta la flecha no hace nada: no se lleva el foco a otro control.
    if (to >= 0 && to <= _last && to != at) widget.onIndex(to);
    return KeyEventResult.handled;
  }

  void _onFocus(bool focused) {
    setState(() => _focused = focused);
    if (!focused && widget.index != _last) widget.onIndex(_last);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final at = w.index;
    return Semantics(
      container: true,
      slider: true,
      label: w.label,
      value: w.describe(at),
      increasedValue: at < _last ? w.describe(at + 1) : null,
      decreasedValue: at > 0 ? w.describe(at - 1) : null,
      onIncrease: at < _last ? () => w.onIndex(at + 1) : null,
      onDecrease: at > 0 ? () => w.onIndex(at - 1) : null,
      child: Focus(
        onKeyEvent: _onKey,
        onFocusChange: _onFocus,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(
            shape: RoundedRectangleBorder(
              side: _focused ? focusRing(c.ink) : BorderSide.none,
            ),
          ),
          child: _chart(context),
        ),
      ),
    );
  }

  Widget _chart(BuildContext context) {
    final c = context.colors;
    final w = widget;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // El lector usa el deslizador; estos gestos son para el dedo.
          excludeFromSemantics: true,
          onTapDown: (d) => _touch(d.localPosition.dx, width),
          onTapUp: (_) => _release(),
          onTapCancel: () {
            // Si el toque se volvió arrastre, sigue; si no, se acabó.
            if (!_dragging) _release();
          },
          onHorizontalDragStart: (d) {
            _dragging = true;
            _touch(d.localPosition.dx, width);
          },
          onHorizontalDragUpdate: (d) => _touch(d.localPosition.dx, width),
          onHorizontalDragEnd: (_) {
            _dragging = false;
            _release();
          },
          onHorizontalDragCancel: () {
            _dragging = false;
            _release();
          },
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge([_reveal, _sun]),
              builder: (context, _) => CustomPaint(
                size: Size(width, w.height + _sunRadius),
                painter: _TerrainPainter(
                  _Terrain(
                    steps: w.steps,
                    lower: w.lower,
                    sunAt: _sun.value.clamp(0, _last).toDouble(),
                    reveal: AppMotion.enter.transform(_reveal.value),
                    sun: c.sun,
                    soft: c.terraces.first,
                    strong: c.ground,
                    below: c.deficit,
                    line: c.ink,
                    sky: c.sky,
                    bleed: PageBleed.of(context),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// La cifra de una gráfica que se recorre. Al cambiar de vista se dice sola,
/// como en cualquier pantalla; mientras [quiet], no: ya está hablando el
/// deslizador (o el resultado sobre el teclado) y se oiría todo dos veces.
class ScrubFigure extends StatefulWidget {
  const ScrubFigure({required this.quiet, required this.figure, super.key});

  final bool quiet;
  final Figure figure;

  @override
  State<ScrubFigure> createState() => _ScrubFigureState();
}

class _ScrubFigureState extends State<ScrubFigure> {
  final _store = _ScrubStore();
  int _version = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store.page = context.getInheritedWidgetOfExactType<FigureMemory>()?.store;
  }

  @override
  void didUpdateWidget(ScrubFigure old) {
    super.didUpdateWidget(old);
    // La que ya se dijo sola seguiría hablando: se arma otra, callada.
    if (widget.quiet && !old.quiet && _store.spoke) {
      _version++;
      _store.spoke = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    _store.quiet = widget.quiet;
    return FigureMemory(
      store: _store,
      child: KeyedSubtree(key: ValueKey(_version), child: widget.figure),
    );
  }
}

class _ScrubStore extends FigureStore {
  /// La memoria de la página.
  FigureStore? page;
  bool quiet = false;

  /// La cifra de ahora se dijo sola.
  bool spoke = false;

  @override
  bool changes(String spoken) {
    if (quiet || !(page?.changes(spoken) ?? false)) return false;
    return spoke = true;
  }
}

/// Lo que el pintor necesita, ya resuelto, y las cuentas de dónde cae cada
/// escalón. El toque y el dibujo usan las mismas.
@immutable
class _Terrain {
  const _Terrain({
    required this.steps,
    required this.lower,
    required this.sunAt,
    required this.reveal,
    required this.sun,
    required this.soft,
    required this.strong,
    required this.below,
    required this.line,
    required this.sky,
    required this.bleed,
  });

  final List<int> steps;
  final List<int>? lower;

  /// Escalón del sol; entre dos, mientras viaja.
  final double sunAt;
  final double reveal;
  final Color sun;

  /// Los escalones van en [soft] y el que está bajo el sol, en [strong]. Si
  /// tienen dos partes, [strong] es siempre la de abajo.
  final Color soft;
  final Color strong;

  /// Lo que está bajo cero.
  final Color below;
  final Color line;
  final Color sky;
  final EdgeInsets bleed;

  static double _stepWidth(double width, int n) =>
      n < 2 ? 0 : (width - _lastStep) / (n - 1);

  static double left(int i, double width, int n) =>
      n < 2 ? 0 : i * _stepWidth(width, n);

  static double right(int i, double width, int n) =>
      i >= n - 1 ? width : left(i + 1, width, n);

  static double center(double at, double width, int n) {
    double mid(int i) => (left(i, width, n) + right(i, width, n)) / 2;
    final i = at.floor();
    return i >= n - 1 ? mid(n - 1) : lerpDouble(mid(i), mid(i + 1), at - i)!;
  }

  static int indexAt(double dx, double width, int n) {
    if (n < 2 || dx >= width - _lastStep) return n - 1;
    return (dx / _stepWidth(width, n)).floor().clamp(0, n - 2);
  }

  @override
  bool operator ==(Object other) =>
      other is _Terrain &&
      listEquals(other.steps, steps) &&
      listEquals(other.lower, lower) &&
      other.sunAt == sunAt &&
      other.reveal == reveal &&
      other.sun == sun &&
      other.soft == soft &&
      other.strong == strong &&
      other.bleed == bleed;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(steps),
    lower == null ? null : Object.hashAll(lower!),
    sunAt,
    reveal,
    sun,
    soft,
    strong,
    bleed,
  );
}

class _TerrainPainter extends CustomPainter {
  _TerrainPainter(this.t);

  final _Terrain t;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final n = t.steps.length;
    if (n == 0) return;
    // El cero siempre entra en el dibujo: es la base.
    final low = math.min(0, t.steps.reduce(math.min));
    final high = math.max(math.max(0, t.steps.reduce(math.max)), low + 1);
    final plot = size.height - _sunRadius;
    double y(num v) => _sunRadius + plot * (1 - (v - low) / (high - low));
    final zero = y(0);

    // El sol va detrás del terreno y nunca se ve bajo el cero.
    final at = t.sunAt;
    final from = t.steps[at.floor()];
    final to = t.steps[at.ceil()];
    final rise = lerpDouble(_sunRadius * 1.4, 0, t.reveal)!;
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(-t.bleed.left, 0, size.width + t.bleed.right, zero),
      )
      ..drawCircle(
        Offset(
          _Terrain.center(at, size.width, n),
          y(lerpDouble(from, to, at - at.floor())!) + rise,
        ),
        _sunRadius,
        _paint..color = t.sun,
      )
      ..restore();

    final selected = at.round();
    for (var i = 0; i < n; i++) {
      final last = i == n - 1;
      // Los escalones entran desde la izquierda, como las terrazas del Inicio;
      // el último ya está: es donde se apoya el sol.
      final slide = last ? 1 : t.reveal;
      final l = i == 0
          ? -t.bleed.left
          : _Terrain.left(i, size.width, n) * slide;
      final r = last
          ? size.width + t.bleed.right
          : _Terrain.right(i, size.width, n) * slide - _gap;
      final v = t.steps[i];
      if (!last) {
        // El sol no se cuela por las rendijas.
        canvas.drawRect(
          Rect.fromLTRB(l, math.min(y(v), zero), r + _gap, zero),
          _paint..color = t.sky,
        );
      }
      if (v < 0) {
        canvas.drawRect(
          Rect.fromLTRB(l, zero, r, y(v)),
          _paint..color = t.below,
        );
        continue;
      }
      final on = i == selected;
      final lower = t.lower?[i];
      if (lower == null) {
        canvas.drawRect(
          Rect.fromLTRB(l, y(v), r, zero + 0.5),
          _paint..color = on ? t.strong : t.soft,
        );
        continue;
      }
      final split = y(lower.clamp(0, v));
      canvas
        ..drawRect(
          Rect.fromLTRB(l, y(v), r, split + 0.5),
          _paint..color = t.soft,
        )
        ..drawRect(
          Rect.fromLTRB(l, split, r, zero + 0.5),
          _paint..color = t.strong,
        );
    }

    // Con valores a los dos lados, el cero se marca: es la referencia.
    if (low < 0) {
      canvas.drawRect(
        Rect.fromLTRB(
          -t.bleed.left,
          zero - 0.5,
          size.width + t.bleed.right,
          zero + 0.5,
        ),
        _paint..color = t.line,
      );
    }
  }

  @override
  bool shouldRepaint(_TerrainPainter old) => old.t != t;
}

/// La tierra bajo un [StepChart]: la base de los escalones y el eje, escrito.
class StepChartGround extends StatelessWidget {
  const StepChartGround({required this.start, required this.end, super.key});

  /// Qué hay a la izquierda ("26 de julio: $21.514.544").
  final String start;

  /// Qué hay a la derecha ("Hoy").
  final String end;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = AppTypography.micro.copyWith(color: c.onGround);
    return BleedBox(
      color: c.ground,
      // El deslizador ya dice estos datos.
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.gutter,
            vertical: AppSpace.sm,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpace.md,
              children: [
                Text(start, style: style),
                Text(end, style: style),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Qué es cada tono de una gráfica, con su cifra: no hay que adivinarlo por
/// el color.
class ChartKey extends StatelessWidget {
  const ChartKey({
    required this.color,
    required this.label,
    required this.value,
    super.key,
    this.spoken,
    this.outlined = false,
  });

  final Color color;
  final String label;
  final String value;

  /// [value] como lo dice el lector de pantalla.
  final String? spoken;

  /// Se dibuja como contorno (lo que no se eligió).
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: '$label: ${spoken ?? value}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: SizedBox.square(
              dimension: 10,
              child: DecoratedBox(
                decoration: outlined
                    ? BoxDecoration(border: Border.all(color: color, width: 2))
                    : BoxDecoration(color: color),
              ),
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTypography.small.copyWith(color: c.onSkyMuted),
                ),
                Text(value, style: AppTypography.amount.copyWith(color: c.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
