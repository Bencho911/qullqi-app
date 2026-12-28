import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';

/// Días para que el pago de una tarjeta se marque como urgente.
const int _urgentDays = 3;

/// Una cuenta o tarjeta en una lista: cuál es, cuánto hay (o cuánto se debe)
/// y, solo si pasa algo, qué.
///
/// Si el permiso venció, la fila dice de cuándo es el saldo y trae al lado la
/// forma de resolverlo.
class AccountRow extends StatelessWidget {
  const AccountRow({
    required this.account,
    required this.now,
    super.key,
    this.showOwnership = false,
    this.onTap,
  });

  final Account account;
  final DateTime now;

  /// Por defecto abre su detalle.
  final VoidCallback? onTap;

  /// Marca lo del negocio (solo en la vista Todo).
  final bool showOwnership;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = account;
    final expired = a.status == ConnectionStatus.needsReconnect;
    final business = showOwnership && a.ownership == Ownership.business;
    final amount = a.isCard ? a.debt : a.balance;
    final (subtitle, color) = _status(context);
    final row = RowTile(
      onTap: onTap ?? () => context.push(Routes.account(a.id)),
      leading: AccountBadge(a),
      title: a.listName,
      // Un nombre largo baja de línea; no se corta.
      titleMaxLines: 4,
      subtitle: subtitle,
      subtitleColor: color,
      tags: [if (business) const Tag('Negocio', tone: TagTone.business)],
      value: MoneyText(
        amount,
        // Cada fila cuenta su propio cambio, no el de la vecina.
        key: ValueKey(a.id),
        color: expired ? c.inkMuted : null,
      ),
      semanticLabel: Cop.spokenRow([
        a.spokenName,
        if (!a.isCard && !a.isManual) a.spokenLine,
        accountHolds(a, pesos: Cop.spoken),
        // Lo que quedó a favor ya se dijo arriba.
        if (expired || (a.isCard && a.credit == 0) || a.isManual) subtitle,
        if (business) 'Negocio',
      ]),
    );
    if (!expired) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.only(
            left: AppSpace.gutter + AppSize.leading + AppSpace.sm,
            right: AppSpace.gutter,
            bottom: AppSpace.sm,
          ),
          child: AppChip(
            label: 'Reconectar',
            icon: AppIcons.syncing,
            semanticLabel: 'Reconectar ${a.institution}',
            onTap: () => context.push(Routes.reconnect(a.id)),
          ),
        ),
      ],
    );
  }

  /// La segunda línea: lo que distingue la cuenta o, si pasa algo, qué.
  (String, Color?) _status(BuildContext context) {
    final c = context.colors;
    final a = account;
    if (a.status == ConnectionStatus.needsReconnect) {
      final of = a.isCard ? 'Dato' : 'Saldo';
      return ('Venció el permiso. $of ${dataAge(a.lastSync, now)}', c.danger);
    }
    if (a.isManual) {
      final own = a.secondaryLine;
      // "Efectivo, efectivo" no dice nada.
      return (
        own == a.institution ? 'La llevas tú' : '$own, la llevas tú',
        null,
      );
    }
    if (!a.isCard) return (a.secondaryLine, null);
    final due = a.paymentDue;
    if (a.credit > 0) return (accountHolds(a), null);
    if (a.debt == 0) return ('No debes nada', null);
    if (due == null || (a.statementBalance ?? 0) == 0) {
      return (a.institution, null);
    }
    // Con el mínimo cubierto ya no hay prisa ni nada vencido.
    if (a.minimumCovered) return ('Ya cubriste el mínimo', null);
    final days = daysBetween(now, due);
    return (
      Dates.dueLabel(due, now),
      days < 0
          ? c.danger
          : days <= _urgentDays
          ? c.warning
          : null,
    );
  }
}
