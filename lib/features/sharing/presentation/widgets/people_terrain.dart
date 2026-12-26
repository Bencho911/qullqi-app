import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/page_bleed.dart';

/// Alguien de pie en [PeopleTerrain].
@immutable
class Standing {
  const Standing({
    required this.id,
    required this.name,
    this.level = 0,
    this.avatar,
  });

  final String id;

  /// Nombre corto, bajo sus pies.
  final String name;

  /// Cuánta plata ha puesto de más (positivo) o cuánta le falta (negativo).
  final int level;

  /// Quién es. Sin dibujo eres tú: el sol marca dónde estás.
  final Widget? avatar;

  bool get isMe => avatar == null;
}

/// Personas de pie sobre un terreno: quien ha puesto de más queda arriba y
/// quien debe, abajo. Quedar a mano es que el terreno quede plano, y es buena
/// noticia: al anotar el pago se ve aplanarse y el sol, que eres tú, sale
/// entero.
///
/// La línea es donde nadie debe nada. Su nombre va en la punta, sobre el cielo
/// y por fuera de quien está más abajo: dentro de una columna parecería el
/// nombre de esa persona.
class PeopleTerrain extends StatefulWidget {
  const PeopleTerrain({
    required this.people,
    super.key,
    this.semanticLabel,
    this.plot = 84,
    this.showNames = true,
    this.showAmounts = true,
  });

  final List<Standing> people;

  /// Lo mismo, dicho en palabras para el lector de pantalla. Sin esto es solo
  /// un dibujo: lo de al lado ya lo dice.
  final String? semanticLabel;

  /// Alto entre quien está más arriba y quien está más abajo.
  final double plot;

  /// Nombre bajo cada persona, si cabe.
  final bool showNames;

  /// Debajo del nombre, cuánto ha puesto de más o cuánto le falta.
  final bool showAmounts;

  @override
  State<PeopleTerrain> createState() => _PeopleTerrainState();
}

class _PeopleTerrainState extends State<PeopleTerrain>
    with SingleTickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: AppMotion.reveal,
    value: 1,
  );
  late List<Standing> _people = _sorted(widget.people);
  late _Shape _from = _Shape.of(_people);
  late _Shape _to = _from;

  /// De quien está más arriba a quien está más abajo, como las terrazas.
  static List<Standing> _sorted(List<Standing> people) {
    final indexed = people.indexed.toList()
      ..sort((a, b) {
        final byLevel = b.$2.level.compareTo(a.$2.level);
        return byLevel != 0 ? byLevel : a.$1.compareTo(b.$1);
      });
    return [for (final (_, p) in indexed) p];
  }

  _Shape get _shown =>
      _Shape.lerp(_from, _to, AppMotion.enter.transform(_move.value));

  @override
  void didUpdateWidget(PeopleTerrain old) {
    super.didUpdateWidget(old);
    final byId = {for (final p in widget.people) p.id: p};
    final same =
        byId.length == _people.length &&
        _people.every((p) => byId.containsKey(p.id));
    if (!same) {
      // Llegó o salió alguien: es otro terreno.
      _people = _sorted(widget.people);
      _from = _to = _Shape.of(_people);
      return;
    }
    // Cada quien se queda en su sitio; solo cambia su altura.
    final shown = _shown;
    _people = [for (final p in _people) byId[p.id]!];
    final next = _Shape.of(_people);
    if (next == _to) return;
    _from = shown;
    _to = next;
    if (AppMotion.reduced(context)) {
      _move.value = 1;
    } else {
      _move.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: widget.semanticLabel != null,
      label: widget.semanticLabel,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final m = _Measures.of(context, widget, box.maxWidth);
          return RepaintBoundary(
            child: AnimatedBuilder(
              animation: _move,
              builder: (context, names) => _terrain(context, m, box, names),
              child: m.names ? _Names(_people, amounts: m.amounts) : null,
            ),
          );
        },
      ),
    );
  }

  Widget _terrain(
    BuildContext context,
    _Measures m,
    BoxConstraints box,
    Widget? names,
  ) {
    final c = context.colors;
    final shape = _shown;
    final headroom = m.avatar + AppSpace.sm;
    double y(double level) => headroom + widget.plot * level;
    final tail = m.tail * shape.mark;
    final column = (box.maxWidth - tail) / _people.length;
    final zero = y(shape.zero);
    // Cuánto cielo queda bajo la punta de la línea.
    final under = widget.plot * (shape.levels.reduce(math.max) - shape.zero);
    return SizedBox(
      height: headroom + widget.plot + m.base,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _TerrainPainter(
                tops: [for (final l in shape.levels) y(l)],
                tail: tail,
                zero: zero,
                // La línea termina donde empieza su nombre.
                lineCut: m.mark == null
                    ? 0
                    : (AppSpace.gutter + m.mark!.width + _Measures.gap) *
                          shape.mark,
                me: _people.indexWhere((p) => p.isMe),
                sunRadius: math.min(m.avatar * 0.68, column * 0.4),
                sunRise: shape.even,
                sky: c.onSkyMuted,
                ground: c.ground,
                onGround: c.onGround,
                sun: c.sun,
                bleed: PageBleed.of(context),
              ),
            ),
          ),
          if (m.mark case final mark? when shape.mark > 0)
            Positioned(
              right: AppSpace.gutter,
              // Centrado en la línea; si no alcanza a caber debajo, encima.
              top: zero - mark.height + (under - 2).clamp(0.0, mark.height / 2),
              child: Opacity(
                opacity: shape.mark,
                child: Text(
                  _Measures.evenLabel,
                  style: AppTypography.micro.copyWith(color: c.onSkyMuted),
                ),
              ),
            ),
          for (final (i, p) in _people.indexed)
            if (p.avatar != null)
              Positioned(
                left: column * (i + 0.5) - m.avatar / 2,
                top: y(shape.levels[i]) - m.avatar,
                width: m.avatar,
                height: m.avatar,
                child: FittedBox(child: p.avatar),
              ),
          if (names != null)
            Positioned(
              left: 0,
              right: tail,
              bottom: AppSpace.xs + 2,
              child: names,
            ),
        ],
      ),
    );
  }
}

/// Qué cabe en el ancho que hay: nombres, montos y el nombre de la línea.
@immutable
class _Measures {
  const _Measures({
    required this.avatar,
    required this.base,
    required this.names,
    required this.amounts,
    required this.tail,
    this.mark,
  });

  factory _Measures.of(BuildContext context, PeopleTerrain w, double width) {
    final n = w.people.length;
    final names =
        w.showNames && width / n >= _nameWidth && !isLargeText(context);
    final need = w.showAmounts ? _amountWidth : _nameWidth;
    final painter = TextPainter(
      text: const TextSpan(text: evenLabel, style: AppTypography.micro),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final text = painter.size;
    painter.dispose();
    // A la derecha de la última persona ya hay media columna libre: solo se
    // corre lo que falte.
    final room = AppSpace.gutter + text.width + gap + _maxAvatar / 2;
    final tail = math.max(0, (room - width / (2 * n)) / (1 - 1 / (2 * n)));
    // Primero que se lean las personas; después, la línea.
    final marked = names && (width - tail) / n >= need;
    final column = (width - (marked ? tail : 0)) / n;
    return _Measures(
      avatar: math.min(_maxAvatar, column - AppSpace.xxs),
      base: !names
          ? 28
          : w.showAmounts
          ? 56
          : 40,
      names: names,
      amounts: w.showAmounts && column >= _amountWidth,
      tail: marked ? tail.toDouble() : 0,
      mark: marked ? text : null,
    );
  }

  static const String evenLabel = 'A mano';

  /// Aire entre el nombre de la línea y lo que tiene al lado.
  static const double gap = 6;
  static const double _maxAvatar = 34;

  /// Lo mínimo para que un nombre se lea, y para que se lea su monto.
  static const double _nameWidth = 56;
  static const double _amountWidth = 84;

  final double avatar;

  /// Tierra bajo quien está más abajo, donde van los nombres.
  final double base;
  final bool names;
  final bool amounts;

  /// Lo que se alarga el terreno después de la última persona.
  final double tail;

  /// Cuánto mide el nombre de la línea, o `null` si no cabe.
  final Size? mark;
}

/// Las alturas del terreno: 0 es arriba y 1, abajo.
@immutable
class _Shape {
  const _Shape(this.levels, this.zero, {this.mark = 0, this.even = 0});

  factory _Shape.of(List<Standing> people) {
    var high = 0;
    var low = 0;
    for (final p in people) {
      high = math.max(high, p.level);
      low = math.min(low, p.level);
    }
    final span = high - low;
    if (span == 0) {
      return _Shape([for (final _ in people) 0.5], 0.5, even: 1);
    }
    double at(int level) => (high - level) / span;
    return _Shape(
      [for (final p in people) at(p.level)],
      at(0),
      // Si quien quedó en la punta está por encima de la línea, no hay cielo
      // donde escribir.
      mark: people.last.level < 0 ? 1 : 0,
    );
  }

  factory _Shape.lerp(_Shape a, _Shape b, double t) => _Shape(
    [for (final (i, l) in a.levels.indexed) lerpDouble(l, b.levels[i], t)!],
    lerpDouble(a.zero, b.zero, t)!,
    mark: lerpDouble(a.mark, b.mark, t)!,
    even: lerpDouble(a.even, b.even, t)!,
  );

  final List<double> levels;

  /// Donde queda todo el mundo a mano.
  final double zero;

  /// Cuánto se ve el nombre de la línea, de 0 a 1. En un terreno plano sobra.
  final double mark;

  /// Qué tan a mano están todos: 1 es que nadie debe nada.
  final double even;

  @override
  bool operator ==(Object other) =>
      other is _Shape &&
      other.zero == zero &&
      other.mark == mark &&
      other.even == even &&
      other.levels.length == levels.length &&
      other.levels.indexed.every((e) => levels[e.$1] == e.$2);

  @override
  int get hashCode => Object.hash(zero, mark, even, Object.hashAll(levels));
}

class _TerrainPainter extends CustomPainter {
  _TerrainPainter({
    required this.tops,
    required this.tail,
    required this.zero,
    required this.lineCut,
    required this.me,
    required this.sunRadius,
    required this.sunRise,
    required this.sky,
    required this.ground,
    required this.onGround,
    required this.sun,
    required this.bleed,
  });

  /// Altura de cada persona, de izquierda a derecha.
  final List<double> tops;

  /// Lo que sigue después de la última persona, a la altura más baja.
  final double tail;
  final double zero;

  /// Lo que la línea deja libre en la punta para su nombre.
  final double lineCut;

  /// Tu sitio, o -1 si no estás.
  final int me;
  final double sunRadius;

  /// Cuánto ha salido el sol: 0 es a medias tras la tierra y 1, entero.
  final double sunRise;
  final Color sky;
  final Color ground;
  final Color onGround;
  final Color sun;
  final EdgeInsets bleed;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final column = (size.width - tail) / tops.length;
    final left = -bleed.left;
    final right = size.width + bleed.right;
    void line(double from, double to, Color color) => canvas.drawRect(
      Rect.fromLTRB(from, zero - 0.5, to, zero + 0.5),
      _paint..color = color,
    );
    void block(double from, double to, double top) => canvas.drawRect(
      Rect.fromLTRB(from, top, to, size.height + 1),
      _paint..color = ground,
    );

    line(
      left,
      lineCut > 0 ? size.width - lineCut : right,
      sky.withValues(alpha: 0.45),
    );
    if (me >= 0) {
      canvas.drawCircle(
        Offset(column * (me + 0.5), tops[me] - sunRadius * sunRise),
        sunRadius,
        _paint..color = sun,
      );
    }
    for (final (i, top) in tops.indexed) {
      final from = i == 0 ? left : column * i;
      // Medio píxel de más: sin rendijas entre vecinos.
      final to = i == tops.length - 1 && tail == 0
          ? right
          : column * (i + 1) + 0.5;
      block(from, to, top);
      if (top < zero - 1) line(from, to, onGround.withValues(alpha: 0.35));
    }
    if (tail > 0) block(size.width - tail, right, tops.reduce(math.max));
  }

  @override
  bool shouldRepaint(_TerrainPainter old) =>
      old.zero != zero ||
      old.tail != tail ||
      old.lineCut != lineCut ||
      old.me != me ||
      old.sunRadius != sunRadius ||
      old.sunRise != sunRise ||
      old.ground != ground ||
      old.bleed != bleed ||
      old.tops.length != tops.length ||
      old.tops.indexed.any((e) => tops[e.$1] != e.$2);
}

/// El nombre de cada quien y cuánto ha puesto de más o le falta. Lo que no cabe
/// se ajusta entero: un nombre a medias no dice quién es.
class _Names extends StatelessWidget {
  const _Names(this.people, {required this.amounts});

  final List<Standing> people;
  final bool amounts;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.onGround;
    final uneven = people.any((p) => p.level != 0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in people)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxs),
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      p.isMe ? 'Tú' : p.name,
                      style: AppTypography.label.copyWith(color: color),
                    ),
                  ),
                  if (amounts && uneven)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        Cop.format(p.level, signed: true),
                        style: AppTypography.small.copyWith(
                          color: color,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
