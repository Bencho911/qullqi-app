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
import 'package:inti/features/transactions/domain/transfer_guess.dart';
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
    this.within,
    this.owner,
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

  /// La cuenta que se está mirando. Ahí su nombre sobra en cada fila, y un
  /// traslado sí lleva signo: a esa cuenta le entró o le salió.
  final String? within;

  /// De quién es esa cuenta: lo de la otra parte de la plata se marca.
  final Ownership? owner;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = transaction;
    final name = movementName(t, accounts);
    final account = accounts.where((a) => a.id == t.accountId).firstOrNull;
    final here = within;
    final owner = this.owner;
    // El banco recibió la orden y dijo que llega hoy.
    final onItsWay = t.pending && daysBetween(t.date, now) <= 0;
    final when = [
      if (showDay) Dates.relativeDay(t.date, now).toLowerCase(),
      // Lo de un extracto, o lo anotado días después, no trae hora.
      if (t.date != dateOnly(t.date)) Dates.time(t.date),
    ].join(' ');
    final where = [
      if (here == null) ?account?.shortName,
      if (when.isNotEmpty) when,
    ].join(', ');
    final subtitle = where.isEmpty
        ? t.category.name
        : '${where[0].toUpperCase()}${where.substring(1)}';
    final mark = owner != null
        ? t.ownership != owner && !t.isTransfer
        : showOwnership && t.ownership == Ownership.business;
    final review = t.needsReview && showReview;
    final (signed, color) = switch (t.kind) {
      TransactionKind.income => (t.amount, c.income),
      TransactionKind.expense => (-t.amount, c.ink),
      TransactionKind.transfer => (
        here == null ? t.amount : t.effectOn(here),
        c.transfer,
      ),
    };
    final signedAmount =
        t.kind == TransactionKind.income || (t.isTransfer && here != null);
    return RowTile(
      onTap: onTap,
      showChevron: false,
      semanticLabel: Cop.spokenRow([
        name,
        if (!t.isTransfer || here == null)
          t.kind.label
        else if (signed < 0)
          'Traslado que salió'
        else
          'Traslado que llegó',
        if (!t.isTransfer) t.category.name,
        Cop.spoken(t.amount),
        if (where.isNotEmpty) subtitle,
        if (onItsWay) 'En camino',
        if (review) 'Por revisar',
        if (mark) t.ownership.label,
      ]),
      leading: CategoryIcon(t.category),
      title: name,
      // Lo que escribe el banco es largo, y es lo único que dice qué fue.
      titleMaxLines: 5,
      subtitle: subtitle,
      tags: [
        if (onItsWay) const Tag('En camino', tone: TagTone.transfer),
        if (review) const Tag('Por revisar', tone: TagTone.transfer),
        if (mark)
          Tag(
            t.ownership.label,
            tone: t.ownership == Ownership.business
                ? TagTone.business
                : TagTone.neutral,
          ),
      ],
      value: Text(
        Cop.format(signed, signed: signedAmount),
        style: AppTypography.amount.copyWith(color: color),
      ),
    );
  }
}
