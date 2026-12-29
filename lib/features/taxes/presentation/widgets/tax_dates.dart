import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/reports/domain/summaries.dart' show monthTitle;
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/taxes/presentation/tax_document_sheet.dart';

/// Días antes de una fecha en que se marca como cercana.
const int _soonDays = 7;

/// Una fecha del calendario, venga del IVA o del documento.
typedef TaxDate = ({
  String title,
  String detail,
  DateTime due,
  bool ifEmployer,

  /// De qué bimestre es, si es la del IVA ([IvaPeriod.id]).
  String? period,

  /// Cuánto sería, si ya se pudo calcular.
  int? estimate,
});

/// Las fechas del documento y la del IVA, de la más próxima a la más lejana.
List<TaxDate> taxDates({
  required List<Obligation> obligations,
  required bool hasBusiness,
  required DateTime now,

  /// El IVA de cada bimestre abierto; `null` si aún no se ha calculado. La
  /// fecha se sabe sin él.
  required List<IvaEstimate>? iva,
}) => [
  for (final o in obligations)
    (
      title: o.title,
      detail: o.detail,
      due: o.due,
      ifEmployer: o.ifEmployer,
      period: null,
      estimate: null,
    ),
  if (hasBusiness)
    for (final (period, estimate) in [
      if (iva == null)
        (ivaPeriod(now), null)
      else
        for (final e in iva) (e.period, e.toPay),
    ])
      (
        title: 'IVA de ${period.label}',
        detail: 'Lo cobrado menos lo pagado',
        due: period.due,
        ifEmployer: false,
        period: period.id,
        estimate: estimate,
      ),
]..sort((a, b) => a.due.compareTo(b.due));

/// "hoy", "mañana", "en 16 días", "hace 2 días".
String inDays(DateTime due, DateTime now) => switch (daysBetween(now, due)) {
  0 => 'hoy',
  1 => 'mañana',
  -1 => 'ayer',
  final n when n < 0 => 'hace ${-n} días',
  final n => 'en $n días',
};

/// Lo que sigue: la fecha es la cifra de esta pantalla.
class NextTaxDate extends StatelessWidget {
  const NextTaxDate({required this.date, required this.now, super.key});

  final TaxDate? date;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = date;
    final (label, figure, caption) = d == null
        ? (
            'Impuestos',
            'Arma tu calendario',
            'Te decimos qué fechas te tocan este año.',
          )
        : (
            'Sigue ${d.title}',
            Dates.day(d.due, now),
            daysBetween(now, d.due) < 0
                ? 'Fue ${inDays(d.due, now)}. Confirma tu fecha: depende de tu '
                      'NIT.'
                : 'Es ${inDays(d.due, now)}.',
          );
    return Padding(
      padding: AppSpace.side.copyWith(bottom: AppSpace.lg),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.strong.copyWith(color: c.ink)),
            const SizedBox(height: AppSpace.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                figure,
                style: AppTypography.display.copyWith(color: c.ink),
              ),
            ),
            const SizedBox(height: AppSpace.xxs),
            Text(
              caption,
              style: AppTypography.body.copyWith(color: c.onSkyMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Las fechas, mes por mes.
class TaxDatesSection extends StatelessWidget {
  const TaxDatesSection({
    required this.dates,
    required this.now,
    required this.missingDocument,
    super.key,
  });

  final List<TaxDate> dates;
  final DateTime now;

  /// Sin documento solo se sabe la del IVA.
  final bool missingDocument;

  @override
  Widget build(BuildContext context) {
    final months = <String, List<TaxDate>>{};
    for (final d in dates) {
      months.putIfAbsent(monthTitle(d.due, now), () => []).add(d);
    }
    return Section(
      title: 'Tus fechas',
      children: [
        for (final MapEntry(key: month, value: list) in months.entries) ...[
          Padding(
            padding: AppSpace.side.copyWith(
              top: AppSpace.md,
              bottom: AppSpace.xxs,
            ),
            child: Text(
              month,
              style: AppTypography.label.copyWith(
                color: context.colors.inkMuted,
              ),
            ),
          ),
          RowGroup(
            children: [for (final d in list) _DateRow(date: d, now: now)],
          ),
          if (list.any((d) => d.period != null))
            const SectionNote(
              'El IVA es un estimado con tus facturas y tus gastos. Lo '
              'restamos de tu disponible cuando faltan 30 días o menos.',
            ),
        ],
        if (missingDocument)
          RowTile(
            leading: const LeadingIcon(AppIcons.identity),
            title: 'Agrega tu cédula o NIT',
            subtitle: 'Sus últimos números deciden el día de las demás fechas',
            onTap: () => unawaited(askTaxDocument(context)),
          ),
      ],
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({required this.date, required this.now});

  final TaxDate date;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = date;
    final soon = daysBetween(now, d.due) <= _soonDays;
    final estimate = d.estimate;
    return RowTile(
      leading: LeadingText(
        '${d.due.day}',
        tint: soon ? Tint(c.warning, c.warningSoft) : null,
      ),
      title: d.title,
      titleMaxLines: 3,
      subtitle: d.detail,
      tags: [
        if (soon)
          Tag(
            '${daysBetween(now, d.due) < 0 ? 'Fue' : 'Es'} '
            '${inDays(d.due, now)}',
            tone: TagTone.warning,
          ),
        if (d.ifEmployer) const Tag('Si tienes empleados'),
      ],
      semanticLabel: Cop.spokenRow([
        d.title,
        '${Dates.day(d.due, now)}, ${inDays(d.due, now)}',
        d.detail,
        if (d.ifEmployer) 'Si tienes empleados',
        if (estimate != null) 'Estimado: ${Cop.spoken(estimate)}',
      ]),
      value: estimate == null
          ? null
          : Column(
              crossAxisAlignment: isLargeText(context)
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                Text(
                  Cop.format(estimate),
                  style: AppTypography.amount.copyWith(color: c.ink),
                ),
                Text(
                  'estimado',
                  style: AppTypography.small.copyWith(color: c.inkMuted),
                ),
              ],
            ),
      onTap: d.period == null
          ? null
          : () => unawaited(context.push(Routes.ivaOf(d.period!))),
    );
  }
}
