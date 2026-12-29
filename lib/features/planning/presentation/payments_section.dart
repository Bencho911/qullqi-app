import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/ordered_slivers.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/presentation/widgets/payment_row.dart';
import 'package:inti/features/planning/domain/payment_plan.dart';
import 'package:inti/features/planning/presentation/widgets/payment_step_row.dart';
import 'package:inti/features/planning/presentation/widgets/plan_header.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/taxes/presentation/widgets/tax_dates.dart';

/// Lo que vence y cuánto queda después, sobre el cielo.
class PaymentsHeader extends ConsumerWidget {
  const PaymentsHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(homeDataProvider)) {
      AsyncValue(:final value?) when value.hasAnyAccount => _Due(value),
      AsyncValue(hasValue: true) || AsyncError() => const SizedBox.shrink(),
      _ => const SkySkeleton(),
    };
  }
}

class _Due extends StatelessWidget {
  const _Due(this.data);

  final HomeData data;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final plan = PaymentPlan.of(d.summary, d.now);
    final h = plan.horizon;
    final nothing = 'No tienes pagos pendientes en estos ${h.days} días.';
    return PlanHeader(
      child: Figure(
        // Otra vista es otra cifra: aparece, no cuenta desde la anterior.
        key: ValueKey(d.scope),
        label: 'Vence de aquí al ${Dates.dayMonth(h.dateOf(h.days))}',
        value: plan.due,
        caption: plan.due == 0
            ? plan.left < 0
                  ? '$nothing Tus cuentas están en rojo por '
                        '${Cop.format(-plan.left)}.'
                  : nothing
            : plan.left < 0
            ? 'Te faltan ${Cop.format(-plan.left)} para pagarlo todo'
                  '${h.start < 0 ? ' y salir del rojo' : ''}.'
            : 'Después te quedan ${Cop.format(plan.left)} para gastar.',
        captionColor: plan.left < 0 ? context.colors.danger : null,
      ),
    );
  }
}

/// Los pagos uno por uno, lo que se cobra solo y las fechas de impuestos.
class PaymentsSliver extends ConsumerWidget {
  const PaymentsSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(homeDataProvider);
    return switch (data) {
      AsyncValue(:final value?) when !value.hasAnyAccount => SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StateView(
              title: 'Conecta una cuenta',
              message:
                  'Verás tus tarjetas y pagos con su fecha, y cuánto te queda '
                  'después de cada uno.',
              actionLabel: 'Conectar un banco',
              onAction: () => context.push(Routes.connectAccount),
              secondaryLabel: 'Empezar con efectivo',
              onSecondary: () => context.push(Routes.manualAccount),
            ),
            // Lo que se le debe a un proveedor se anota sin tener cuentas.
            if (value.summary.payments case final due when due.isNotEmpty)
              Section(
                title: 'Lo que viene',
                children: [
                  RowGroup(
                    children: [
                      for (final p in due)
                        PaymentRow(payment: p, now: value.now),
                    ],
                  ),
                ],
              ),
            // Las fechas salen de la cédula o el NIT, no de las cuentas.
            const _Taxes(),
          ],
        ),
      ),
      AsyncValue(:final value?) => _PaymentsList(data: value),
      AsyncError() => SliverToBoxAdapter(
        child: LoadError(
          what: 'tus pagos',
          retrying: data.isLoading,
          onRetry: () => retryAll(ref, homeSources),
        ),
      ),
      _ => const SliverToBoxAdapter(
        child: LoadingRows(what: 'tus pagos', count: 5),
      ),
    };
  }
}

class _PaymentsList extends StatelessWidget {
  const _PaymentsList({required this.data});

  final HomeData data;

  @override
  Widget build(BuildContext context) {
    final plan = PaymentPlan.of(data.summary, data.now);
    final all = data.scope == Scope.all;
    final overdue = plan.overdue.length;
    final soon = overdue + plan.soon.length;
    return OrderedSliverGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FreshnessNotice(homeSources),
              if (plan.horizon.steps.isNotEmpty) _Start(plan.horizon),
            ],
          ),
        ),
        for (final (title, steps, from) in [
          ('Vencidos', plan.overdue, 0),
          ('Próximos $soonDays días', plan.soon, overdue),
          ('Después', plan.later, soon),
        ])
          if (steps.isNotEmpty)
            _StepGroup(
              title: title,
              steps: steps,
              horizon: plan.horizon,
              from: from,
              showOwnership: all,
            ),
        if (plan.beyond.isNotEmpty)
          SliverToBoxAdapter(
            child: Section(
              title: 'Más adelante',
              children: [
                const SectionNote('Aún no los restamos de tu disponible.'),
                RowGroup(
                  children: [
                    for (final p in plan.beyond)
                      PaymentRow(payment: p, now: data.now),
                  ],
                ),
              ],
            ),
          ),
        const SliverToBoxAdapter(child: _AutomaticCharges()),
        const SliverToBoxAdapter(child: _Taxes()),
      ],
    );
  }
}

/// De cuánta plata se parte: la primera franja, completa.
class _Start extends StatelessWidget {
  const _Start(this.horizon);

  final Horizon horizon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoneyStripLegend(short: horizon.end < 0),
        FactRow.money('Hoy en tus cuentas', horizon.start),
        Padding(
          padding: AppSpace.side,
          child: MoneyStrip(
            before: horizon.start,
            after: horizon.start,
            horizon: horizon,
          ),
        ),
      ],
    ),
  );
}

class _StepGroup extends StatelessWidget {
  const _StepGroup({
    required this.title,
    required this.steps,
    required this.horizon,
    required this.from,
    required this.showOwnership,
  });

  final String title;
  final List<HorizonStep> steps;
  final Horizon horizon;

  /// Cuántos pagos hay antes de este grupo.
  final int from;
  final bool showOwnership;

  @override
  Widget build(BuildContext context) {
    final total = steps.fold<int>(0, (s, p) => s + p.payment.amount);
    return OrderedSliverGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Section(
            title: title,
            // Con un solo pago, el total repetiría su monto.
            trailing: steps.length < 2
                ? null
                : Text(
                    Cop.format(total),
                    semanticsLabel: 'Suman ${Cop.spoken(total)}',
                    style: AppTypography.amount.copyWith(
                      color: context.colors.inkMuted,
                    ),
                  ),
            children: const [],
          ),
        ),
        SliverList.builder(
          itemCount: steps.length,
          itemBuilder: (context, i) => PaymentStepRow(
            step: steps[i],
            horizon: horizon,
            index: from + i,
            showOwnership: showOwnership,
          ),
        ),
      ],
    );
  }
}

/// Lo que se cobra solo cada mes (Netflix, el gimnasio): un resumen que lleva
/// a la lista.
class _AutomaticCharges extends ConsumerWidget {
  const _AutomaticCharges();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(homeDataProvider).value?.scope;
    final now = ref.watch(nowProvider);
    // Salen de los movimientos, que ya cargaron con los pagos.
    final charges = (ref.watch(recurringProvider).value ?? const [])
        .where((c) => scope == null || c.ownership.visibleIn(scope))
        .toList();
    final next = charges
        .where((c) => daysBetween(now, c.nextDate) >= 0)
        .firstOrNull;
    return Section(
      title: 'Se cobran solos',
      children: [
        RowTile(
          leading: const LeadingIcon(AppIcons.recurring),
          title: 'Cobros que se repiten',
          subtitle: charges.isEmpty
              ? 'Aún no vemos ninguno'
              : next == null
              ? 'Suscripciones y planes de cada mes'
              : 'Sigue ${next.title}, el ${Dates.dayMonth(next.nextDate)}',
          value: charges.isEmpty
              ? null
              : AmountPer(monthlyTotal(charges), 'al mes'),
          showChevron: true,
          onTap: () => unawaited(context.push(Routes.recurring)),
        ),
        if (charges.isNotEmpty)
          const SectionNote(
            'No están en los pagos de arriba y todavía no los restamos de tu '
            'disponible.',
          ),
      ],
    );
  }
}

/// Las próximas fechas de impuestos y el camino a lo demás. Sin negocio es la
/// única entrada, y por eso nombra lo que hay adentro.
class _Taxes extends ConsumerWidget {
  const _Taxes();

  static const int _shown = 2;
  static const String _inside = 'Tus fechas, el 4x1000 y lo de la renta';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watch(taxDocumentProvider);
    final now = ref.watch(nowProvider);
    void open() => unawaited(context.push(Routes.taxes));
    if (document == null) {
      return Section(
        title: 'Impuestos',
        children: [
          RowTile(
            leading: const LeadingIcon(AppIcons.taxes),
            title: _inside,
            subtitle: 'Con tu cédula o NIT te decimos qué fechas te tocan',
            onTap: open,
          ),
        ],
      );
    }
    final dates = buildTaxCalendar(
      document: document,
      now: now,
      hasBusiness: ref.watch(currentUserProvider).hasBusiness,
    );
    return Section(
      title: 'Impuestos',
      children: [
        RowGroup(
          children: [
            for (final o in dates.take(_shown))
              RowTile(
                leading: LeadingText('${o.due.day}'),
                title: o.title,
                subtitle: '${Dates.dayMonth(o.due)}, ${inDays(o.due, now)}',
                onTap: open,
              ),
            RowTile(
              leading: const LeadingIcon(AppIcons.taxes),
              title: 'Todo lo de impuestos',
              subtitle: _inside,
              onTap: open,
            ),
          ],
        ),
      ],
    );
  }
}
