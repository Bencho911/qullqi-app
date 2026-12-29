import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/rates.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/accounts/presentation/widgets/account_movements.dart';
import 'package:inti/features/accounts/presentation/widgets/account_settings.dart';
import 'package:inti/features/accounts/presentation/widgets/identity_header.dart';
import 'package:inti/features/debts/domain/card_debts.dart';
import 'package:inti/features/debts/domain/debt_plan.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';

/// Días para que el pago se marque como urgente.
const int _urgentDays = 3;

/// Una tarjeta de crédito: cuánto debes, cuándo hay que pagar y cuánto cuesta
/// pagar solo el mínimo.
class CardView extends ConsumerWidget {
  const CardView({required this.card, required this.onRemoved, super.key});

  final Account card;

  /// Ya se quitó: hay que salir de aquí.
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = card;
    final now = ref.watch(nowProvider);
    final limit = a.creditLimit ?? 0;
    final used = limit == 0 ? 0.0 : a.debt / limit;
    final minimum = minimumOnly(a);
    return AppPage.sky(
      title: a.shortName,
      onRefresh: a.isManual
          ? null
          : () => refreshAccounts(context, ref, sources: accountSources),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IdentityHeader(
            badge: AccountBadge(a, size: identityBadgeSize),
            title: a.shortName,
            subtitle: a.institution,
            semanticLabel: '${a.spokenName}. ${a.institution}',
          ),
          Figure(
            label: a.credit > 0 ? 'A tu favor' : 'Debes',
            value: a.credit > 0 ? a.credit : a.debt,
            caption: a.credit > 0
                ? 'No debes nada. Lo próximo que compres sale primero de ahí.'
                : a.debt == 0
                ? 'No debes nada en esta tarjeta.'
                : limit == 0
                ? null
                : a.availableCredit < 0
                ? 'Te pasaste ${Cop.format(-a.availableCredit)} de tu cupo.'
                : 'Usas el ${Cop.percent(used * 100)} de tu cupo. Te quedan '
                      '${Cop.format(a.availableCredit)}.',
          ),
          if (limit > 0)
            Padding(
              padding: AppSpace.side.copyWith(top: AppSpace.md),
              child: Meter(
                value: used,
                semanticLabel: 'Cupo usado',
                onSky: true,
                tone: used >= 0.9
                    ? MeterTone.danger
                    : used >= 0.7
                    ? MeterTone.warning
                    : MeterTone.normal,
              ),
            ),
          const SizedBox(height: AppSpace.lg),
        ],
      ),
      footer: a.debt == 0
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Pagar tarjeta',
                onPressed: () => context.push(
                  Routes.moveMoney,
                  extra: MovePreset(toId: a.id),
                ),
              ),
            ),
      children: [
        FreshnessNotice(accountSources),
        if (a.status == ConnectionStatus.needsReconnect)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              tone: MessageTone.danger,
              icon: AppIcons.disconnect,
              title: 'Venció el permiso de ${a.institution}',
              message: 'Ves el dato ${dataAge(a.lastSync, now)}.',
              actionLabel: 'Reconectar ${a.institution}',
              onAction: () => context.push(Routes.reconnect(a.id)),
            ),
          ),
        if (a.debt > 0) _NextPayment(card: a, now: now),
        if (minimum != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: _MinimumCost(card: a, result: minimum),
          ),
        AccountMovements(account: a, first: a.debt == 0),
        if (limit > 0 || a.interestRate != null)
          Section(
            title: 'Datos de la tarjeta',
            children: [
              FactList(
                children: [
                  if (limit > 0) FactRow.money('Cupo total', limit),
                  if (a.interestRate != null)
                    FactRow('Intereses', perYear(a.interestRate!)),
                ],
              ),
            ],
          ),
        AccountSettings(account: a, onRemoved: onRemoved),
      ],
    );
  }
}

/// Cuándo hay que pagar y cuánto: todo o lo mínimo. Con el mínimo cubierto
/// deja de pedirlo: dice qué falta para no pagar intereses.
class _NextPayment extends StatelessWidget {
  const _NextPayment({required this.card, required this.now});

  final Account card;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final due = card.paymentDue;
    final total = card.statementBalance ?? 0;
    final minimum = card.minimumPayment;
    final days = due == null ? null : daysBetween(now, due);
    return Section(
      title: 'Tu próximo pago',
      first: true,
      trailing: days == null || total == 0 || card.minimumCovered
          ? null
          : Tag(
              Dates.dueLabel(due!, now),
              tone: days < 0
                  ? TagTone.danger
                  : days <= _urgentDays
                  ? TagTone.warning
                  : TagTone.neutral,
            ),
      children: [
        if (total == 0)
          const SectionNote('Este mes ya no tienes que pagar nada.')
        else if (card.minimumCovered)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: InlineNotice(
              icon: AppIcons.success,
              title: 'Ya cubriste el mínimo',
              message: _whatIsLeft(total, due, now),
            ),
          )
        else
          FactList(
            children: [
              if (due != null) FactRow('Paga hasta el', Dates.day(due, now)),
              FactRow.money('Pago total', total, emphasis: true),
              if (minimum != null)
                FactRow.money(
                  // Se pagó una parte: la cifra es lo que falta, no el mínimo.
                  minimum == card.monthlyMinimum
                      ? 'Pago mínimo'
                      : 'Falta para el mínimo',
                  minimum,
                ),
            ],
          ),
      ],
    );
  }

  static String _whatIsLeft(int total, DateTime? due, DateTime now) {
    final left = Cop.format(total);
    if (due == null) {
      return 'Paga los $left que faltan antes de la fecha límite y no te '
          'cobran intereses.';
    }
    final day = Dates.day(due, now);
    return daysBetween(now, due) < 0
        ? 'Faltan $left, y ya cobran intereses: el plazo para no pagarlos era '
              'el $day.'
        : 'Paga los $left que faltan hasta el $day y no te cobran intereses.';
  }
}

/// Lo que cuesta pagar solo el mínimo, en pesos y en tiempo.
class _MinimumCost extends StatelessWidget {
  const _MinimumCost({required this.card, required this.result});

  final Account card;
  final DebtResult result;

  @override
  Widget build(BuildContext context) {
    final rate = perYear(card.interestRate!);
    return InlineNotice(
      icon: AppIcons.percent,
      title: result.completed
          ? 'Pagar solo el mínimo te cuesta '
                '${Cop.format(result.totalInterest)} en intereses'
          : 'Con solo el mínimo no terminas de pagarla',
      message: result.completed
          ? 'Tardarías ${Dates.span(result.months)} en terminar, al $rate y '
                'sin compras nuevas.'
          : 'Al $rate, los intereses crecen más rápido que ese pago.',
      actionLabel: 'Ver plan para tus tarjetas',
      onAction: () => context.push(Routes.debtPlan),
    );
  }
}
