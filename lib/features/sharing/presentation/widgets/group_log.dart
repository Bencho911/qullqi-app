import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';

/// La historia del grupo: gastos y pagos, del más reciente al más antiguo. Si
/// hay de varios meses, cada mes lleva su título.
class GroupLog extends StatelessWidget {
  const GroupLog(
    this.account, {
    required this.now,
    required this.onExpense,
    required this.onPayment,
    super.key,
  });

  final GroupAccount account;
  final DateTime now;

  /// `null` mientras se guarda algo: se ven igual, pero no se abren.
  final ValueChanged<SharedExpense>? onExpense;
  final ValueChanged<Settlement>? onPayment;

  static bool _sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  @override
  Widget build(BuildContext context) {
    final log = account.log;
    return SliverList.builder(
      itemCount: log.length,
      itemBuilder: (context, i) {
        final date = log[i].date;
        final opens = i == 0 || !_sameMonth(log[i - 1].date, date);
        final closes =
            i == log.length - 1 || !_sameMonth(log[i + 1].date, date);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (opens && !_sameMonth(log.first.date, log.last.date))
              _MonthTitle(date, first: i == 0),
            switch (log[i]) {
              ExpenseEvent(:final expense) => _ExpenseRow(
                account,
                expense,
                now: now,
                onTap: onExpense == null ? null : () => onExpense!(expense),
              ),
              PaymentEvent(:final payment) => _PaymentRow(
                account,
                payment,
                now: now,
                onTap: onPayment == null ? null : () => onPayment!(payment),
              ),
            },
            if (!closes) const RowDivider(),
          ],
        );
      },
    );
  }
}

class _MonthTitle extends StatelessWidget {
  const _MonthTitle(this.date, {required this.first});

  final DateTime date;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(
      top: first ? 0 : AppSpace.md,
      bottom: AppSpace.xxs,
    ),
    child: Semantics(
      header: true,
      child: Text(
        '${capital(Dates.month(date))} de ${date.year}',
        style: AppTypography.label.copyWith(color: context.colors.inkMuted),
      ),
    ),
  );
}

/// Un gasto: qué fue, quién lo pagó y cuánto costó. Al tocarlo se ve el
/// reparto.
class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow(
    this.account,
    this.expense, {
    required this.now,
    required this.onTap,
  });

  final GroupAccount account;
  final SharedExpense expense;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final e = expense;
    final payer = account.person(e.paidBy);
    final detail = '${paidByLine(payer)}, ${dayOf(e.date, now)}';
    return RowTile(
      leading: PersonAvatar.of(payer),
      title: e.title,
      subtitle: detail,
      semanticLabel: Cop.spokenRow([
        e.title,
        Cop.spoken(e.amount),
        detail,
        myShareLine(e.shares[meId] ?? 0, pesos: Cop.spoken),
      ]),
      value: MoneyText(e.amount, animate: false),
      actions: true,
      onTap: onTap,
    );
  }
}

/// Un pago entre dos personas, anotado al quedar a mano.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow(
    this.account,
    this.payment, {
    required this.now,
    required this.onTap,
  });

  final GroupAccount account;
  final Settlement payment;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final from = account.person(payment.from);
    final to = account.person(payment.to);
    final day = dayOf(payment.date, now);
    return RowTile(
      leading: const LeadingIcon(AppIcons.debt),
      title: paidBackLine(from, to),
      subtitle: capital(day),
      semanticLabel:
          '${paidBackLine(from, to, payment.amount, Cop.spoken)}, $day',
      value: MoneyText(payment.amount, animate: false),
      actions: true,
      onTap: onTap,
    );
  }
}
