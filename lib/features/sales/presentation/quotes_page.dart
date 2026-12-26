import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/due_landscape.dart';
import 'package:inti/features/business/presentation/widgets/figure_skeleton.dart';
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

/// Cómo va una cotización, en pocas palabras. Lo mismo en la lista y en el
/// detalle.
String quoteState(Quote q, DateTime now) => switch (q.statusAt(now)) {
  QuoteStatus.draft => 'Sin enviar',
  QuoteStatus.sent || QuoteStatus.expired => Dates.dueLabel(q.validUntil, now),
  QuoteStatus.accepted => 'La aceptó',
  QuoteStatus.rejected => 'No la aceptó',
};

/// Cotizaciones: cuánta plata está esperando respuesta y cómo va cada una.
class QuotesPage extends ConsumerWidget {
  const QuotesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quotes = ref.watch(quotesProvider);
    final now = ref.watch(nowProvider);
    final all = quotes.value ?? const <Quote>[];
    void create() => unawaited(context.push(Routes.newQuote));
    void retry() => ref.invalidate(quotesProvider);

    List<Quote> of(QuoteStatus s) =>
        all.where((q) => q.statusAt(now) == s).toList()
          ..sort((a, b) => a.validUntil.compareTo(b.validUntil));
    final waiting = of(QuoteStatus.sent);
    final groups = [
      ('Por responder', waiting),
      ('Vencidas sin respuesta', of(QuoteStatus.expired)),
      ('Borradores', of(QuoteStatus.draft)),
      ('Aceptadas', of(QuoteStatus.accepted)),
      ('Rechazadas', of(QuoteStatus.rejected)),
    ].where((g) => g.$2.isNotEmpty).toList();

    return AppPage.sky(
      title: 'Cotizaciones',
      header: switch (quotes) {
        AsyncValue(:final value?) when value.isNotEmpty => _Waiting(
          waiting,
          now,
        ),
        AsyncValue(hasValue: false, hasError: false) => const FigureSkeleton(),
        _ => const SizedBox.shrink(),
      },
      footer: all.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Crear cotización',
                icon: AppIcons.add,
                onPressed: create,
              ),
            ),
      slivers: [
        for (final (n, (title, items)) in groups.indexed)
          SliverGroup(
            title: title,
            count: items.length,
            first: n == 0,
            builder: (i) => _QuoteRow(items[i], now: now),
          ),
      ],
      children: [
        AsyncView(
          value: quotes,
          what: 'tus cotizaciones',
          onRetry: retry,
          builder: (value) => value.isEmpty
              ? StateView(
                  title: 'Propón un precio',
                  message:
                      'Arma una cotización y compártela. Si tu cliente la '
                      'acepta, la conviertes en factura con un toque.',
                  actionLabel: 'Crear cotización',
                  onAction: create,
                )
              : StaleNotice(
                  sources: [quotes],
                  what: 'tus cotizaciones',
                  onRetry: retry,
                ),
        ),
      ],
    );
  }
}

/// La plata que está esperando respuesta, y hasta cuándo sirve cada una.
class _Waiting extends StatelessWidget {
  const _Waiting(this.waiting, this.now);

  final List<Quote> waiting;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Figure(
        label: 'Esperando respuesta',
        value: waiting.fold(0, (s, q) => s + q.total),
        caption: waiting.isEmpty
            ? 'No tienes cotizaciones por responder.'
            : nextDue(
                waiting.first.validUntil,
                now: now,
                count: waiting.length,
                one: 'Es una cotización',
                first: 'La primera',
              ),
      ),
      if (waiting.isEmpty)
        const SizedBox(height: AppSpace.lg)
      else
        DueLandscape(
          now: now,
          items: [
            for (final q in waiting)
              (name: q.client, amount: q.total, due: q.validUntil),
          ],
        ),
    ],
  );
}

class _QuoteRow extends StatelessWidget {
  const _QuoteRow(this.quote, {required this.now});

  final Quote quote;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final q = quote;
    final status = q.statusAt(now);
    final open = status == QuoteStatus.sent || status == QuoteStatus.draft;
    final state = quoteState(q, now);
    return RowTile(
      onTap: () => context.push(Routes.quote(q.id)),
      semanticLabel: Cop.spokenRow([
        q.client,
        'Cotización ${q.number}',
        state,
        Cop.spoken(q.total),
      ]),
      leading: switch (status) {
        QuoteStatus.sent ||
        QuoteStatus.expired => LeadingText('${q.validUntil.day}'),
        QuoteStatus.draft => const LeadingIcon(AppIcons.edit),
        QuoteStatus.accepted => const LeadingIcon(AppIcons.check),
        QuoteStatus.rejected => const LeadingIcon(AppIcons.blocked),
      },
      title: q.client,
      subtitle: '${q.number}. $state',
      value: RowAmount(q.total, muted: !open),
    );
  }
}
