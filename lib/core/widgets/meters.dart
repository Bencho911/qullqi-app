import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/pressable.dart';

enum MeterTone { normal, warning, danger, done }

Color _toneColor(BuildContext context, MeterTone tone) {
  final c = context.colors;
  return switch (tone) {
    MeterTone.normal => c.terraces.first,
    MeterTone.warning => c.warningFill,
    MeterTone.danger => c.danger,
    MeterTone.done => c.income,
  };
}

//// Barra de avance de esquinas rectas. [value] va de 0 a 1.
class Meter extends StatelessWidget {
  const Meter({
    required this.value,
    required this.semanticLabel,
    super.key,
    this.tone = MeterTone.normal,
    this.height = 10,
    this.onSky = false,
  });

  final double value;
  final String semanticLabel;
  final MeterTone tone;
  final double height;
  final bool onSky;

  @override
  Widget build(BuildContext context) => _MeterBody(
    value: value.clamp(0, 1),
    semanticLabel: semanticLabel,
    semanticValue: Cop.percent(value * 100),
    tone: tone,
    height: height,
    onSky: onSky,
  );
}

/// Avance de algo que tiene un tope y una fecha (un presupuesto, un plazo).
///
/// Marca hoy: si la barra lo pasa, se va más rápido que los días. En el cielo,
/// donde está la cifra de la pantalla, hoy es el sol; en una fila es una raya,
/// porque el sol es uno solo. Lo que supera el tope se dibuja después de la
/// línea, en rojo, en vez de esconderse en una barra llena.
class PaceMeter extends StatelessWidget {
  const PaceMeter({
    required this.value,
    required this.today,
    required this.semanticLabel,
    super.key,
    this.tone = MeterTone.normal,
    this.limitAt = 1,
    this.height = 10,
    this.onSky = false,
  });

  /// Cuánto va, donde 1 es el tope. Puede pasar de 1.
  final double value;

  /// Por dónde va el plazo, de 0 a 1. Más de 1 si ya se pasó la fecha: hoy
  /// queda después de la línea.
  final double today;
  final String semanticLabel;
  final MeterTone tone;

  /// Fracción del ancho donde cae el tope. En una lista va igual en todas las
  /// barras para poder compararlas (ver [limitFor]).
  final double limitAt;
  final double height;
  final bool onSky;

  /// Dónde poner el tope para que quepa la barra que más se pasó.
  static double limitFor(Iterable<double> values) {
    final max = values.fold<double>(1, math.max);
    return math.max(0.62, 1 / max);
  }

  @override
  Widget build(BuildContext context) => _MeterBody(
    value: math.min(value * limitAt, 1),
    semanticLabel: semanticLabel,
    semanticValue: Cop.percent(value * 100),
    tone: tone,
    height: height,
    onSky: onSky,
    limit: limitAt,
    today: (today * limitAt).clamp(0.0, 1.0),
  );
}

class _MeterBody extends StatelessWidget {
  const _MeterBody({
    required this.value,
    required this.semanticLabel,
    required this.semanticValue,
    required this.tone,
    required this.height,
    required this.onSky,
    this.limit,
    this.today,
  });

  final double value;
  final String semanticLabel;
  final String semanticValue;
  final MeterTone tone;
  final double height;
  final bool onSky;
  final double? limit;
  final double? today;

  /// El sol y la línea del tope sobresalen un poco de la barra.
  static const double _out = 4;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: semanticLabel,
      value: semanticValue,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: limit == null ? 0 : _out),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: TweenAnimationBuilder<double>(
            // Sin punto de partida: al abrir muestra el dato, no un cero falso.
            tween: Tween(end: value),
            duration: AppMotion.of(context, AppMotion.reveal),
            curve: AppMotion.enter,
            builder: (context, t, _) => CustomPaint(
              painter: _MeterPainter(
                value: t,
                limit: limit,
                today: today,
                color: _toneColor(context, tone),
                overColor: c.danger,
                track: onSky ? c.skySoft : c.softPressed,
                line: c.ink,
                sun: onSky ? c.sun : null,
                halo: onSky ? c.sky : c.page,
                out: _out,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter({
    required this.value,
    required this.limit,
    required this.today,
    required this.color,
    required this.overColor,
    required this.track,
    required this.line,
    required this.sun,
    required this.halo,
    required this.out,
  });

  final double value;
  final double? limit;
  final double? today;
  final Color color;
  final Color overColor;
  final Color track;
  final Color line;

  /// Color del sol que marca hoy; `null` si va con una raya.
  final Color? sun;
  final Color halo;
  final double out;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final end = size.width * (limit ?? 1);
    final x = size.width * value;
    canvas
      ..drawRect(Rect.fromLTRB(0, 0, end, size.height), _paint..color = track)
      ..drawRect(
        Rect.fromLTRB(0, 0, math.min(x, end), size.height),
        _paint..color = color,
      );
    if (limit != null) {
      if (x > end) {
        canvas.drawRect(
          Rect.fromLTRB(end + 2, 0, x, size.height),
          _paint..color = overColor,
        );
      }
      canvas.drawRect(
        Rect.fromLTRB(end - 1, -out, end + 1, size.height + out),
        _paint..color = line,
      );
    }
    final now = today;
    if (now == null) return;
    if (sun case final sun?) {
      final r = size.height / 2 + 1;
      final center = Offset(
        (size.width * now).clamp(r, size.width - r),
        size.height / 2,
      );
      canvas
        ..drawCircle(center, r + 2, _paint..color = halo)
        ..drawCircle(center, r, _paint..color = sun);
      return;
    }
    // Más corta que la del tope, con un respiro a cada lado para verse también
    // sobre la barra llena.
    final at = (size.width * now).clamp(2.0, size.width - 2);
    canvas
      ..drawRect(
        Rect.fromLTRB(at - 2.5, 0, at + 2.5, size.height),
        _paint..color = halo,
      )
      ..drawRect(
        Rect.fromLTRB(at - 1, -2, at + 1, size.height + 2),
        _paint..color = line,
      );
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.value != value ||
      old.limit != limit ||
      old.today != today ||
      old.color != color ||
      old.track != track ||
      old.sun != sun ||
      old.halo != halo;
}

/// Explica la raya de las barras ("Hoy: va el 77 % del mes").
class TodayLegend extends StatelessWidget {
  const TodayLegend(this.text, {super.key, this.padding = AppSpace.side});

  final String text;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // El dibujo, frente a la primera línea aunque la letra grande la parta en
    // varias.
    final line = MediaQuery.textScalerOf(context).scale(
      AppTypography.small.fontSize! * (AppTypography.small.height ?? 1.2),
    );
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 14,
            height: math.max(14, line),
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  height: 10,
                  width: double.infinity,
                  child: ColoredBox(color: c.softPressed),
                ),
                SizedBox(height: 14, width: 2, child: ColoredBox(color: c.ink)),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Text(
              text,
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

// Una parte de un total.
@immutable
class Part {
  const Part(this.label, this.value, this.color);

  final String label;
  final int value;
  final Color color;
}

/// Un total repartido en franjas, con su leyenda debajo. Las franjas llevan
/// una rendija para distinguirse sin depender del color.
class PartsBar extends StatelessWidget {
  const PartsBar({required this.parts, super.key, this.height = 14});

  final List<Part> parts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = parts.where((p) => p.value > 0).toList();
    final total = shown.fold<int>(0, (s, p) => s + p.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: [
                if (total == 0)
                  Expanded(child: ColoredBox(color: c.skySoft))
                else
                  for (final p in shown)
                    Expanded(
                      // Una parte pequeña igual se ve.
                      flex: math.max(12, p.value * 1000 ~/ total),
                      child: ColoredBox(color: p.color),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.lg,
          runSpacing: AppSpace.xs,
          children: [for (final p in parts) _PartLegend(p)],
        ),
      ],
    );
  }
}

class _PartLegend extends StatelessWidget {
  const _PartLegend(this.part);

  final Part part;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: '${part.label}: ${Cop.spoken(part.value)}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: SizedBox.square(
              dimension: 10,
              child: ColoredBox(color: part.color),
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  part.label,
                  style: AppTypography.small.copyWith(color: c.onSkyMuted),
                ),
                // Miles de millones, con la letra al doble, no caben: se
                // ajustan enteros.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    Cop.format(part.value),
                    softWrap: false,
                    style: AppTypography.amount.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Barras horizontales ordenadas de mayor a menor, con el monto escrito al
/// lado: se compara el largo y se lee la cifra, sin ejes ni leyenda.
class RankedBars extends StatelessWidget {
  const RankedBars({required this.items, super.key});

  final List<RankedItem> items;

  @override
  Widget build(BuildContext context) {
    final max = items.fold<int>(1, (m, i) => math.max(m, i.value));
    return Column(
      children: [
        for (final i in items) _RankedBar(item: i, share: i.value / max),
      ],
    );
  }
}

/// Una fila de [RankedBars].
@immutable
class RankedItem {
  const RankedItem({
    required this.label,
    required this.value,
    this.note,
    this.icon,
    this.onTap,
  });

  final String label;
  final int value;

  /// Dato corto junto al nombre ("49 %").
  final String? note;
  final IconData? icon;
  final VoidCallback? onTap;
}

class _RankedBar extends StatelessWidget {
  const _RankedBar({required this.item, required this.share});

  final RankedItem item;
  final double share;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = Text.rich(
      TextSpan(
        text: item.label,
        children: [
          if (item.note != null)
            TextSpan(
              text: '  ${item.note}',
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
        ],
      ),
      style: AppTypography.strong.copyWith(color: c.ink),
    );
    final amount = Text(
      Cop.format(item.value),
      style: AppTypography.amount.copyWith(color: c.ink),
    );
    final row = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.gutter,
        vertical: AppSpace.sm - 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (item.icon != null) ...[
                Icon(item.icon, size: AppSize.iconSm, color: c.inkMuted),
                const SizedBox(width: AppSpace.xs),
              ],
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: AppSpace.sm,
                  children: [name, amount],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xxs + 2),
          Meter(value: share, semanticLabel: item.label, height: 8),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: item.onTap == null ? null : true,
      label: [item.label, Cop.spoken(item.value), ?item.note].join(', '),
      child: item.onTap == null
          ? ExcludeSemantics(child: row)
          : RowInk(
              onTap: item.onTap,
              child: ExcludeSemantics(child: row),
            ),
    );
  }
}
