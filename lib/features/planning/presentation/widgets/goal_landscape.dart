import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/widgets/goal_row.dart';

/// Dónde cae hoy en el dibujo: lo último que se separó también se ve ancho.
const double _todayAt = 0.72;

/// Una meta dibujada: cada vez que se separó plata es un escalón que sube, y
/// el sol se apoya en el último. Es el paisaje del Inicio al revés: allá los
/// pagos bajan, aquí lo separado sube.
class GoalScene extends StatelessWidget {
  const GoalScene({
    required this.goal,
    required this.now,
    required this.height,
    super.key,
    this.level,
    this.sunLevel,
    this.sunX = 0.84,
    this.sunRadius = 28,
    this.headroom,
  });

  final Goal goal;
  final DateTime now;

  /// Alto total, con el aire del sol.
  final double height;

  /// Hasta dónde se dibujan los escalones (0 a 1); por defecto, lo que lleva.
  final double? level;

  /// Altura del sol; por defecto, sobre el último escalón.
  final double? sunLevel;

  /// Dónde está el sol, de izquierda (0) a derecha (1).
  final double sunX;
  final double sunRadius;

  /// Aire sobre la línea de la meta; por defecto, el radio del sol.
  final double? headroom;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = level ?? goal.ratio;
    final steps = <Terrace>[];
    final sorted = [...goal.contributions]
      ..sort((a, b) => a.date.compareTo(b.date));
    var saved = 0;
    for (final (i, s) in sorted.indexed) {
      final from = saved / goal.target;
      saved += s.amount;
      if (from >= top) break;
      final days = math.max(daysBetween(sorted.first.date, now), 1);
      final start = daysBetween(sorted.first.date, s.date) / days * _todayAt;
      steps.add(
        Terrace(
          // El dibujo va reflejado: los escalones llegan al borde derecho.
          reach: 1 - start.clamp(0, _todayAt),
          top: math.min(saved / goal.target, top),
          bottom: from,
          color: c.terraces[i % c.terraces.length],
        ),
      );
    }
    final bleed = PageBleed.of(context);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) => Transform.flip(
          flipX: true,
          child: CustomPaint(
            size: Size(box.maxWidth, height),
            painter: LandscapePainter(
              LandscapeScene(
                terraces: [
                  for (final t in steps)
                    // El primer escalón nace en el borde de la pantalla, no en
                    // el del contenido (tabletas y horizontal).
                    if (t.reach < 1)
                      t
                    else
                      Terrace(
                        reach: 1 + bleed.left / box.maxWidth,
                        top: t.top,
                        bottom: t.bottom,
                        color: t.color,
                      ),
                ],
                sun: c.sun,
                sunX: 1 - sunX,
                sunLevel: sunLevel ?? top,
                sunRadius: sunRadius,
                headroom: headroom ?? sunRadius,
                bleed: EdgeInsets.only(left: bleed.right, right: bleed.left),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El paisaje de una meta en su detalle. Al volver de separar plata, el
/// escalón nuevo sube y el sol con él.
class GoalLandscape extends StatefulWidget {
  const GoalLandscape({required this.goal, required this.now, super.key});

  final Goal goal;
  final DateTime now;

  @override
  State<GoalLandscape> createState() => _GoalLandscapeState();
}

class _GoalLandscapeState extends State<GoalLandscape>
    with SingleTickerProviderStateMixin {
  static const double _height = 164;

  /// Primero termina de irse la pantalla de separar; después se sube.
  static final Duration _duration = AppMotion.standard + AppMotion.reveal;
  static final Curve _curve = Interval(
    AppMotion.standard.inMilliseconds / _duration.inMilliseconds,
    1,
    curve: AppMotion.enter,
  );

  late final AnimationController _rise = AnimationController(
    vsync: this,
    duration: _duration,
    value: 1,
  );
  late double _from = widget.goal.ratio;

  /// Hay un escalón nuevo que todavía no se ha visto subir.
  bool _pending = false;

  double get _level =>
      _from + (widget.goal.ratio - _from) * _curve.transform(_rise.value);

  @override
  void didUpdateWidget(GoalLandscape old) {
    super.didUpdateWidget(old);
    if (old.goal.ratio == widget.goal.ratio) return;
    _from = old.goal.ratio;
    _pending = true;
    _rise.value = 0;
    _climb();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _climb();
  }

  void _climb() {
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    if (!_pending || !visible) return;
    _pending = false;
    if (AppMotion.reduced(context)) {
      _rise.value = 1;
    } else {
      _rise.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final target = widget.goal.target;
    final reached = widget.goal.saved == target;
    return Stack(
      children: [
        // La línea a la que se quiere llegar.
        const Positioned(left: 0, right: 0, top: 28, child: _TargetLine()),
        AnimatedBuilder(
          animation: _rise,
          builder: (context, _) => GoalScene(
            goal: widget.goal,
            now: widget.now,
            height: _height,
            level: _level,
          ),
        ),
        // Con texto grande no cabe sobre la línea: pasa a la base.
        if (!isLargeText(context))
          Positioned(
            left: AppSpace.gutter,
            top: AppSpace.xxs,
            child: Text(
              // Si se completó justo, la cifra de arriba ya la dice.
              reached ? 'Tu meta' : 'Tu meta: ${Cop.format(target)}',
              semanticsLabel: reached ? null : 'Tu meta: ${Cop.spoken(target)}',
              style: AppTypography.label.copyWith(
                color: c.onSkyMuted,
                fontFeatures: AppTypography.tabular,
              ),
            ),
          ),
      ],
    );
  }
}

class _TargetLine extends StatelessWidget {
  const _TargetLine();

  @override
  Widget build(BuildContext context) => BleedBox(
    color: context.colors.onSkyMuted.withValues(alpha: 0.45),
    child: const SizedBox(height: 1, width: double.infinity),
  );
}

/// La base del paisaje: desde cuándo se separa, cuánto falta y para cuándo se
/// quiere.
class GoalGround extends StatelessWidget {
  const GoalGround({required this.goal, required this.now, super.key});

  final Goal goal;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = goal;
    final large = isLargeText(context);
    final axis = AppTypography.micro.copyWith(color: c.onGround);
    DateTime? first;
    for (final s in g.contributions) {
      if (first == null || s.date.isBefore(first)) first = s.date;
    }
    final facts = [
      if (large && g.saved != g.target)
        _Fact('Tu meta', Cop.format(g.target), spoken: Cop.spoken(g.target)),
      if (!g.done)
        _Fact(
          'Te faltan',
          Cop.format(g.missing),
          spoken: Cop.spoken(g.missing),
        ),
      if (!g.done && g.deadline != null)
        _Fact(
          GoalOutlook.of(g, now).expired
              ? 'La querías para'
              : 'La quieres para',
          monthYear(g.deadline!),
        ),
    ];
    return BleedBox(
      color: c.ground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.gutter,
          AppSpace.xs,
          AppSpace.gutter,
          AppSpace.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    first == null || daysBetween(first, now) == 0
                        ? ''
                        : dayWithYear(first, now),
                    style: axis,
                  ),
                  Text('Hoy', style: axis),
                ],
              ),
            ),
            if (facts.isNotEmpty) const SizedBox(height: AppSpace.sm),
            // Con texto grande cada dato va en su línea.
            if (large)
              ...facts
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpace.sm,
                children: [for (final f in facts) Expanded(child: f)],
              ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.spoken});

  final String label;
  final String value;
  final String? spoken;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.onGround;
    return Semantics(
      container: true,
      label: '$label: ${spoken ?? value}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.small.copyWith(color: color)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: AppTypography.heading.copyWith(
                color: color,
                fontFeatures: AppTypography.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "15 de octubre" o, si es de otro año, "15 de octubre de 2025".
String dayWithYear(DateTime d, DateTime now) => d.year == now.year
    ? Dates.dayMonth(d)
    : '${Dates.dayMonth(d)} de ${d.year}';
