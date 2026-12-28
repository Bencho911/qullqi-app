import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/data/taxes_view.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/taxes/presentation/tax_document_sheet.dart';
import 'package:inti/features/taxes/presentation/widgets/tax_dates.dart';

/// Impuestos: qué fecha sigue, el calendario, el 4x1000 y lo que sirve para la
/// renta. Todo son referencias, y la pantalla lo dice.
class TaxesPage extends ConsumerWidget {
  const TaxesPage({super.key});

  static const String _title = 'Impuestos';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watch(taxDocumentProvider);
    final view = ref.watch(taxesViewProvider);
    final now = ref.watch(nowProvider);
    final hasBusiness = ref.watch(currentUserProvider).hasBusiness;

    // Las fechas se saben sin esperar a nadie; solo los montos dependen de las
    // cuentas, los movimientos y las facturas.
    final dates = taxDates(
      obligations: document == null
          ? const []
          : buildTaxCalendar(
              document: document,
              now: now,
              hasBusiness: hasBusiness,
            ),
      hasBusiness: hasBusiness,
      now: now,
      iva: view.value?.iva,
    );
    final sources = taxSources(hasBusiness: hasBusiness);
    void retry() => retryAll(ref, sources);
    return AppPage.sky(
      title: _title,
      header: NextTaxDate(date: dates.firstOrNull, now: now),
      children: [
        FreshnessNotice(sources),
        if (dates.isEmpty)
          const _AskDocument()
        else ...[
          const Padding(
            padding: EdgeInsets.only(top: AppSpace.md),
            child: TrustNote(
              'Son fechas de referencia. La DIAN publica las exactas cada año: '
              'confirma la tuya en dian.gov.co.',
              icon: AppIcons.info,
            ),
          ),
          TaxDatesSection(
            dates: dates,
            now: now,
            missingDocument: document == null,
          ),
        ],
        if (document != null) _Document(document),
        Padding(
          padding: EdgeInsets.only(top: view.failed ? AppSpace.lg : 0),
          child: AsyncView<TaxesView>(
            section: true,
            value: view,
            what: 'tus cifras de impuestos',
            onRetry: retry,
            loading: Padding(
              padding: const EdgeInsets.only(top: AppSpace.section),
              child: SkeletonRows(onRetry: retry),
            ),
            builder: (figures) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _FourPerThousand(
                  gmf: figures.gmf,
                  now: now,
                  whose: _whose(hasBusiness, hidden: figures.hiddenInGmf),
                ),
                for (final year in figures.years)
                  _IncomeTax(
                    year: year.summary,
                    now: now,
                    whose: _whose(hasBusiness, hidden: year.hidden),
                    // Lo que vale para todos se dice una vez, debajo del
                    // último.
                    note: year == figures.years.last,
                    sameAsLast: year.hidden == figures.years.last.hidden,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// De quién es la plata que suman las cifras. No dependen de la vista ni de si
/// el negocio está oculto, porque la renta y el 4x1000 son de la persona: se
/// dice para que nadie las compare con las del Inicio.
String? _whose(bool hasBusiness, {required bool hidden}) => hasBusiness
    ? 'Suma toda tu plata, la personal y la del negocio.'
    : hidden
    ? 'Suma también lo de tu negocio, que tienes oculto.'
    : null;

/// Sin ninguna fecha: para qué se pide el documento y cómo darlo.
class _AskDocument extends StatelessWidget {
  const _AskDocument();

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(top: AppSpace.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionNote(
          'Los últimos números de tu cédula o NIT deciden el día de cada '
          'fecha.',
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpace.md),
        AppButton(
          label: 'Agregar mi cédula o NIT',
          onPressed: () => unawaited(askTaxDocument(context)),
        ),
      ],
    ),
  );
}

class _Document extends StatelessWidget {
  const _Document(this.document);

  final TaxDocument document;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Tu documento',
    children: [
      RowTile(
        leading: const LeadingIcon(AppIcons.identity),
        title: document.masked,
        subtitle: 'Sus últimos números deciden el día de cada fecha',
        semanticLabel: '${document.spoken}. Cambiar documento',
        onTap: () => unawaited(askTaxDocument(context)),
      ),
    ],
  );
}

/// Lo que hay que saber de una cifra, empezando por de quién es (ver
/// [_whose]).
class _FigureNote extends StatelessWidget {
  const _FigureNote(this.whose, this.text);

  final String? whose;
  final String text;

  @override
  Widget build(BuildContext context) => SectionNote(sentences([?whose, text]));
}

class _FourPerThousand extends StatelessWidget {
  const _FourPerThousand({
    required this.gmf,
    required this.now,
    required this.whose,
  });

  final GmfEstimate gmf;
  final DateTime now;

  /// Ver [_whose].
  final String? whose;

  @override
  Widget build(BuildContext context) => Section(
    title: '4x1000 de ${Dates.month(now)}',
    children: [
      FactList(
        children: [
          FactRow.money('Salió de tus cuentas', gmf.base),
          FactRow.money('Te cobraron cerca de', gmf.estimated, emphasis: true),
        ],
      ),
      _FigureNote(
        whose,
        'Si marcaste una cuenta como exenta en tu banco, es menos: ahí no te '
        'cobran hasta unos \$${gmfExemptMillions(now.year)} millones al mes.',
      ),
    ],
  );
}

class _IncomeTax extends StatelessWidget {
  const _IncomeTax({
    required this.year,
    required this.now,
    required this.whose,
    required this.note,
    required this.sameAsLast,
  });

  final YearSummary year;
  final DateTime now;

  /// Ver [_whose].
  final String? whose;

  /// Lleva la explicación.
  final bool note;

  /// [whose] es la misma del último, que ya la dice.
  final bool sameAsLast;

  /// "La renta de 2027" también es la que se presenta en 2027, que es la de
  /// 2026: mientras se declara esa, cada año se nombra por lo que es.
  String get _title => !declaresLastYear(now)
      ? 'Para tu renta de ${year.year}'
      : year.year < now.year
      ? 'Para declarar ${year.year}'
      : 'Lo que va de ${year.year}';

  @override
  Widget build(BuildContext context) => Section(
    title: _title,
    children: [
      FactList(
        children: [
          for (final (category, amount) in year.incomeByCategory.take(3))
            FactRow.money(category.name, amount),
          FactRow.money('Ingresos del año', year.income, emphasis: true),
          FactRow.money('Gastos en salud', year.health),
        ],
      ),
      if (note)
        _FigureNote(
          whose,
          'Es una ayuda con lo que hay en Inti, no una declaración: para '
          'declarar usa tus certificados de ingresos y retenciones.',
        )
      else if (whose != null && !sameAsLast)
        SectionNote(whose!),
    ],
  );
}
