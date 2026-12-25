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
/// quien debe, abajo. Quedar a mano es que el terreno quede plano, y al anotar
/// un pago se ve aplanarse.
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
          final column = box.maxWidth / _people.length;
          final avatar = math.min<double>(34, column - AppSpace.xxs);
          final headroom = avatar + AppSpace.sm;
          final names =
              widget.showNames && column >= 56 && !isLargeText(context);
          final base = !names
              ? 28.0
              : widget.showAmounts
              ? 56.0
              : 40.0;
          return RepaintBoundary(
            child: AnimatedBuilder(
              animation: _move,
              builder: (context, labels) {
                final shape = _shown;
                double y(double level) => headroom + widget.plot * level;
                return SizedBox(
                  height: headroom + widget.plot + base,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _TerrainPainter(
                            tops: [for (final l in shape.levels) y(l)],
                            zero: y(shape.zero),
                            me: _people.indexWhere((p) => p.isMe),
                            sunRadius: math.min(avatar * 0.68, column * 0.4),
                            sky: context.colors.onSkyMuted,
                            ground: context.colors.ground,
                            onGround: context.colors.onGround,
                            sun: context.colors.sun,
                            bleed: PageBleed.of(context),
                          ),
                        ),
                      ),
                      // Qué es la línea, si cabe en el primer bloque: en un
                      // terreno plano no hace falta.
                      if (names &&
                          widget.plot * (shape.zero - shape.levels.first) >= 24)
                        Positioned(
                          left: AppSpace.gutter,
                          top: y(shape.zero) - 19,
                          child: Text(
                            'A mano',
                            style: AppTypography.micro.copyWith(
                              color: context.colors.onGround,
                            ),
                          ),
                        ),
                      for (final (i, p) in _people.indexed)
                        if (p.avatar != null)
                          Positioned(
                            left: column * (i + 0.5) - avatar / 2,
                            top: y(shape.levels[i]) - avatar,
                            width: avatar,
                            height: avatar,
                            child: FittedBox(child: p.avatar),
                          ),
                      if (labels != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: AppSpace.xs + 2,
                          child: labels,
                        ),
                    ],
                  ),
                );
              },
              child: names
                  ? _Names(_people, amounts: widget.showAmounts && column >= 92)
                  : null,
            ),
          );
        },
      ),
    );
  }
}

/// Las alturas del terreno: 0 es arriba y 1, abajo.
@immutable
class _Shape {
  const _Shape(this.levels, this.zero);

  factory _Shape.of(List<Standing> people) {
    var high = 0;
    var low = 0;
    for (final p in people) {
      high = math.max(high, p.level);
      low = math.min(low, p.level);
    }
    final span = high - low;
    if (span == 0) return _Shape([for (final _ in people) 0.5], 0.5);
    double at(int level) => (high - level) / span;
    return _Shape([for (final p in people) at(p.level)], at(0));
  }

  factory _Shape.lerp(_Shape a, _Shape b, double t) => _Shape([
    for (final (i, l) in a.levels.indexed) lerpDouble(l, b.levels[i], t)!,
  ], lerpDouble(a.zero, b.zero, t)!);

  final List<double> levels;

  /// Donde queda todo el mundo a mano.
  final double zero;

  @override
  bool operator ==(Object other) =>
      other is _Shape &&
      other.zero == zero &&
      other.levels.length == levels.length &&
      other.levels.indexed.every((e) => levels[e.$1] == e.$2);

  @override
  int get hashCode => Object.hash(zero, Object.hashAll(levels));
}

class _TerrainPainter extends CustomPainter {
  _TerrainPainter({
    required this.tops,
    required this.zero,
    required this.me,
    required this.sunRadius,
    required this.sky,
    required this.ground,
    required this.onGround,
    required this.sun,
    required this.bleed,
  });

  /// Altura de cada persona, de izquierda a derecha.
  final List<double> tops;
  final double zero;

  /// Tu sitio, o -1 si no estás.
  final int me;
  final double sunRadius;
  final Color sky;
  final Color ground;
  final Color onGround;
  final Color sun;
  final EdgeInsets bleed;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final column = size.width / tops.length;
    final left = -bleed.left;
    final right = size.width + bleed.right;
    void line(double from, double to, Color color) => canvas.drawRect(
      Rect.fromLTRB(from, zero - 0.5, to, zero + 0.5),
      _paint..color = color,
    );

    line(left, right, sky.withValues(alpha: 0.45));
    if (me >= 0) {
      canvas.drawCircle(
        Offset(column * (me + 0.5), tops[me]),
        sunRadius,
        _paint..color = sun,
      );
    }
    for (final (i, top) in tops.indexed) {
      final from = i == 0 ? left : column * i;
      // Medio píxel de más: sin rendijas entre vecinos.
      final to = i == tops.length - 1 ? right : column * (i + 1) + 0.5;
      canvas.drawRect(
        Rect.fromLTRB(from, top, to, size.height + 1),
        _paint..color = ground,
      );
      if (top < zero - 1) line(from, to, onGround.withValues(alpha: 0.35));
    }
  }

  @override
  bool shouldRepaint(_TerrainPainter old) =>
      old.zero != zero ||
      old.me != me ||
      old.sunRadius != sunRadius ||
      old.ground != ground ||
      old.bleed != bleed ||
      old.tops.length != tops.length ||
      old.tops.indexed.any((e) => tops[e.$1] != e.$2);
}

/// El nombre de cada quien y cuánto ha puesto de más o le falta.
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
                  Text(
                    p.isMe ? 'Tú' : p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label.copyWith(color: color),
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
