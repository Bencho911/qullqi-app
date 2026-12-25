import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';

/// Un movimiento como fila: categoría, comercio, cuenta y hora, y el monto.
///
/// Los gastos van en tinta con "−", los ingresos en verde con "+" y los
/// traslados en azul sin signo: esa plata sigue siendo tuya.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    required this.transaction,
    required this.accounts,
    required this.now,
    super.key,
    this.showOwnership = false,
    this.showDay = true,
    this.showReview = true,
    this.showAccount = true,
    this.onTap,
  });

  final Transaction transaction;

  /// Para mostrar el nombre de la cuenta.
  final List<Account> accounts;
  final DateTime now;

  /// Marca lo del negocio (solo en la vista Todo: lo personal es lo esperado
  /// y no necesita marca).
  final bool showOwnership;
  final VoidCallback? onTap;

  /// En listas agrupadas por día el encabezado ya dice el día: solo la hora.
  final bool showDay;

  /// En la pantalla de revisión todos están por revisar: sin etiqueta.
  final bool showReview;

  /// `false` dentro de una cuenta: sería repetir su nombre en cada fila.
  final bool showAccount;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = transaction;
    final account = accounts.where((a) => a.id == t.accountId).firstOrNull;
    final when = [
      if (showDay) Dates.relativeDay(t.date, now).toLowerCase(),
      // Lo de un extracto, o lo anotado días después, no trae hora.
      if (t.date != dateOnly(t.date)) Dates.time(t.date),
    ].join(' ');
    final where = [
      if (showAccount) ?account?.shortName,
      if (when.isNotEmpty) when,
    ].join(', ');
    final subtitle = where.isEmpty
        ? t.category.name
        : '${where[0].toUpperCase()}${where.substring(1)}';
    final business = showOwnership && t.ownership == Ownership.business;
    final review = t.needsReview && showReview;
    final (signed, color) = switch (t.kind) {
      TransactionKind.income => (t.amount, c.income),
      TransactionKind.expense => (-t.amount, c.ink),
      TransactionKind.transfer => (t.amount, c.transfer),
    };
    return RowTile(
      onTap: onTap,
      showChevron: false,
      semanticLabel: [
        t.title,
        t.kind.label,
        if (t.kind != TransactionKind.transfer) t.category.name,
        Cop.spoken(t.amount),
        if (where.isNotEmpty) subtitle,
        if (review) 'Por revisar',
        if (business) 'Negocio',
      ].join('. '),
      leading: CategoryIcon(t.category),
      title: t.title,
      subtitle: subtitle,
      tags: [
        if (review) const Tag('Por revisar', tone: TagTone.transfer),
        if (business) const Tag('Negocio', tone: TagTone.business),
      ],
      value: Text(
        Cop.format(signed, signed: t.kind == TransactionKind.income),
        style: AppTypography.amount.copyWith(color: color),
      ),
    );
  }
}
