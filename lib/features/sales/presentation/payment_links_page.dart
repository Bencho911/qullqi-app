import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sales/presentation/payment_link_sheet.dart';

/// Enlaces de pago: cuáles siguen esperando y cuáles ya pagaron.
class PaymentLinksPage extends ConsumerWidget {
  const PaymentLinksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(paymentLinksProvider);
    final now = ref.watch(nowProvider);
    final all = links.value ?? const <PaymentLink>[];
    void create() => unawaited(context.push(Routes.newPaymentLink));
    void retry() => ref.invalidate(paymentLinksProvider);

    List<PaymentLink> of(Set<PaymentLinkStatus> s) =>
        all.where((l) => s.contains(l.statusAt(now))).toList();
    final active = of({PaymentLinkStatus.active})
      ..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
    final groups = [
      ('Activos', active),
      ('Pagados', of({PaymentLinkStatus.paid})),
      (
        'Vencidos y desactivados',
        of({PaymentLinkStatus.expired, PaymentLinkStatus.cancelled}),
      ),
    ].where((g) => g.$2.isNotEmpty).toList();

    return AppPage.sky(
      title: 'Enlaces de pago',
      header: switch (links) {
        AsyncValue(:final value?) when value.isNotEmpty => Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.lg),
          child: Figure(
            label: 'En enlaces activos',
            value: active.fold(0, (s, l) => s + l.amount),
            caption: active.isEmpty
                ? 'No tienes enlaces activos.'
                : nextDue(
                    active.first.expiresAt,
                    now: now,
                    count: active.length,
                    one: 'Es un enlace',
                    first: 'El primero',
                  ),
          ),
        ),
        AsyncValue(hasValue: false, hasError: false) => const SkySkeleton(),
        _ => const SizedBox.shrink(),
      },
      footer: all.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Crear enlace de pago',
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
            builder: (i) => _LinkRow(
              items[i],
              now: now,
              onTap: () => showPaymentLink(context, ref, items[i]),
            ),
          ),
      ],
      children: [
        AsyncView(
          value: links,
          what: 'tus enlaces de pago',
          onRetry: retry,
          loading: LoadingRows(onRetry: retry),
          builder: (value) => value.isEmpty
              ? StateView(
                  title: 'Crea un enlace por un valor',
                  message:
                      'Le dice a tu cliente qué te paga y cuánto. Todavía no '
                      'recibe el pago: mientras tanto, te paga como siempre.',
                  actionLabel: 'Crear enlace de pago',
                  onAction: create,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FreshnessNotice([paymentLinksProvider]),
                    const SizedBox(height: AppSpace.md),
                    const InlineNotice(
                      title: paymentLinksNotYet,
                      message: paymentLinksMeanwhile,
                    ),
                    const SizedBox(height: AppSpace.xs),
                  ],
                ),
        ),
        // Vacía también puede ser la de ayer.
        if (all.isEmpty) FreshnessNotice([paymentLinksProvider]),
      ],
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow(this.link, {required this.now, required this.onTap});

  final PaymentLink link;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = link;
    final active = l.statusAt(now) == PaymentLinkStatus.active;
    final state = paymentLinkState(l, now);
    return RowTile(
      onTap: onTap,
      actions: active,
      semanticLabel: Cop.spokenRow([
        l.concept,
        ?l.client,
        state,
        Cop.spoken(l.amount),
      ]),
      leading: LeadingIcon(switch (l.statusAt(now)) {
        PaymentLinkStatus.active => AppIcons.paymentLink,
        PaymentLinkStatus.paid => AppIcons.check,
        _ => AppIcons.blocked,
      }),
      title: l.concept,
      subtitle: sentences([?l.client, state]),
      value: RowAmount(l.amount, muted: !active),
    );
  }
}
