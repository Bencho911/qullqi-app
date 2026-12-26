import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/presentation/widgets/payment_row.dart';

/// Un pago y cuánta plata queda después de hacerlo.
///
/// La franja de abajo es todo lo que hay en las cuentas: lo oscuro es lo que
/// queda y el bloque, lo que se lleva este pago. Una debajo de otra forman
/// las mismas terrazas del Inicio, y hacen de separador.
class PaymentStepRow extends StatelessWidget {
  const PaymentStepRow({
    required this.step,
    required this.horizon,
    required this.index,
    super.key,
    this.showOwnership = false,
  });

  final HorizonStep step;
  final Horizon horizon;

  /// Posición en la lista completa: alterna el tono de las terrazas.
  final int index;
  final bool showOwnership;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = step.payment;
    final now = horizon.now;
    final overdue = step.overdue(now);
    final urgent = p.urgentOn(now);
    final minimum = minimumLine(p, Cop.format);
    final short = step.after < 0;
    final due = p.dueLabel(now);
    final business = showOwnership && p.ownership == Ownership.business;
    String left(String Function(int) money) => short
        ? 'Te faltan ${money(-step.after)}'
        : 'Te quedan ${money(step.after)}';

    final title = Text(
      p.title,
      style: AppTypography.strong.copyWith(color: c.ink),
    );
    final amount = Text(
      Cop.format(p.amount),
      style: AppTypography.amount.copyWith(color: c.ink),
    );
    return Semantics(
      container: true,
      button: true,
      label: Cop.spokenRow([
        p.title,
        due,
        Cop.spoken(p.amount),
        ?minimumLine(p, Cop.spoken),
        if (business) 'Negocio',
        '${left(Cop.spoken)} después de pagarlo',
      ]),
      child: RowInk(
        onTap: () => openPayment(context, p),
        child: ExcludeSemantics(
          child: Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LeadingText(
                      '${p.due.day}',
                      tint: overdue
                          ? Tint(c.dangerInk, c.dangerSoft)
                          : urgent
                          ? Tint(c.warning, c.warningSoft)
                          : null,
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Con texto grande el monto baja a su propia línea.
                          if (isLargeText(context)) ...[
                            title,
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: amount,
                            ),
                          ] else
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: title),
                                const SizedBox(width: AppSpace.sm),
                                amount,
                              ],
                            ),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: AppSpace.sm,
                            children: [
                              Text(
                                due,
                                style: AppTypography.small.copyWith(
                                  color: overdue
                                      ? c.danger
                                      : urgent
                                      ? c.warning
                                      : c.inkMuted,
                                  fontWeight: overdue || urgent
                                      ? FontWeight.w600
                                      : null,
                                ),
                              ),
                              Text(
                                left(Cop.format),
                                style: AppTypography.small.copyWith(
                                  color: short ? c.danger : c.inkMuted,
                                  fontWeight: short ? FontWeight.w600 : null,
                                  fontFeatures: AppTypography.tabular,
                                ),
                              ),
                            ],
                          ),
                          if (business || minimum != null)
                            Padding(
                              padding: const EdgeInsets.only(top: AppSpace.xxs),
                              child: Wrap(
                                spacing: AppSpace.xxs,
                                runSpacing: AppSpace.xxs,
                                children: [
                                  if (minimum != null) Tag(minimum),
                                  if (business)
                                    const Tag(
                                      'Negocio',
                                      tone: TagTone.business,
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                MoneyStrip(
                  before: step.before,
                  after: step.after,
                  horizon: horizon,
                  taken: overdue
                      ? c.danger
                      : c.terraces[index % c.terraces.length],
                ),
                const SizedBox(height: AppSpace.xxs),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Qué es cada color de las franjas. Va una vez, antes de la primera: sin esto
/// parecen un separador grueso.
///
/// El lector no la dice: tampoco las franjas, porque cada fila ya cuenta cuánto
/// queda.
class MoneyStripLegend extends StatelessWidget {
  const MoneyStripLegend({super.key, this.short = false});

  /// La plata no alcanza: hay franjas con lo que falta.
  final bool short;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Padding(
        padding: AppSpace.side,
        child: Wrap(
          spacing: AppSpace.md,
          runSpacing: AppSpace.xxs,
          children: [
            _StripKey('Lo que te queda', [c.ground]),
            // Los pagos alternan entre estos tonos.
            _StripKey('Lo que pagas', c.terraces),
            if (short) _StripKey('Lo que falta', [c.deficit]),
          ],
        ),
      ),
    );
  }
}

class _StripKey extends StatelessWidget {
  const _StripKey(this.label, this.colors);

  final String label;
  final List<Color> colors;

  static const double _size = 12;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox.square(
        dimension: _size,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final color in colors)
              Expanded(child: ColoredBox(color: color)),
          ],
        ),
      ),
      const SizedBox(width: AppSpace.xs - 2),
      Flexible(
        child: Text(
          label,
          style: AppTypography.small.copyWith(color: context.colors.inkMuted),
        ),
      ),
    ],
  );
}

/// Franja con la plata que hay, la que se lleva un pago y la que falta. Todas
/// las de una lista comparten la escala del [horizon].
class MoneyStrip extends StatelessWidget {
  const MoneyStrip({
    required this.before,
    required this.after,
    required this.horizon,
    super.key,
    this.taken,
  });

  /// Lo que hay antes y después del pago; iguales si no se paga nada.
  final int before;
  final int after;
  final Horizon horizon;

  /// Color de lo que se lleva el pago.
  final Color? taken;

  static const double _height = 6;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: CustomPaint(
        size: const Size(double.infinity, _height),
        painter: _StripPainter(
          before: before,
          after: after,
          lowest: math.min(0, horizon.end),
          highest: math.max(horizon.start, 1),
          left: c.ground,
          taken: taken ?? c.terraces.first,
          missing: c.deficit,
          track: c.soft,
        ),
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({
    required this.before,
    required this.after,
    required this.lowest,
    required this.highest,
    required this.left,
    required this.taken,
    required this.missing,
    required this.track,
  });

  final int before;
  final int after;
  final int lowest;
  final int highest;
  final Color left;
  final Color taken;
  final Color missing;
  final Color track;
  final Paint _paint = Paint();

  /// Un pago pequeño igual se ve.
  static const double _minimum = 3;
  static const double _gap = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    double x(num money) => (money - lowest) / (highest - lowest) * size.width;
    void bar(double from, double to, Color color) {
      if (to <= from) return;
      canvas.drawRect(
        Rect.fromLTRB(from, 0, to, size.height),
        _paint..color = color,
      );
    }

    bar(0, size.width, track);
    bar(x(0), x(after), left);
    if (before > after && before > 0) {
      final to = math.max(x(before), _minimum);
      final from = math.min(
        x(math.max(after, 0)) + (after > 0 ? _gap : 0),
        to - _minimum,
      );
      bar(from, to, taken);
    }
    // Lo que falta crece hacia la izquierda del cero.
    bar(x(after), x(math.min(before, 0)), missing);
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.before != before ||
      old.after != after ||
      old.lowest != lowest ||
      old.highest != highest ||
      old.left != left ||
      old.taken != taken;
}
