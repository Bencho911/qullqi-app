import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/institution_colors.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// Lo que hay en una cuenta, lo que se debe en una tarjeta o lo que quedó a
/// favor en ella: "Tienes $850.000", "Debes $1.320.000", "A tu favor $180.000".
///
/// Con [ownMoney] va en la moneda de la cuenta ("Tienes USD 300,50"), y con
/// [spoken], como lo dice el lector.
String accountHolds(Account a, {bool ownMoney = false, bool spoken = false}) {
  final (verb, pesos) = a.credit > 0
      ? ('A tu favor', a.credit)
      : a.isCard
      ? ('Debes', a.debt)
      : ('Tienes', a.balance);
  final amount = ownMoney && a.isForeign
      ? (spoken ? foreignSpoken : foreignText)(pesos / a.rate, a.currency)
      : (spoken ? Cop.spoken : Cop.format)(pesos);
  return '$verb $amount';
}

/// Círculo de una cuenta: las iniciales en el color de su banco. Las tarjetas
/// de crédito llevan además una franja, para no confundirlas con la cuenta
/// del mismo banco.
class AccountBadge extends StatelessWidget {
  const AccountBadge(this.account, {super.key, this.size = AppSize.leading});

  final Account account;
  final double size;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final tint = InstitutionColors.of(a.badge);
    if (a.kind == AccountKind.cash) {
      return LeadingIcon(AppIcons.cash, size: size);
    }
    final circle = LeadingText(a.initials, tint: tint, size: size);
    if (!a.isCard) return circle;
    final c = context.colors;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          Positioned(
            right: -4,
            bottom: -2,
            child: DecoratedBox(
              decoration: BoxDecoration(color: c.page, shape: BoxShape.circle),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(AppIcons.card, size: size * 0.32, color: c.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tus cuentas en una fila que se desliza, con "Conectar" al final.
class AccountCarousel extends StatelessWidget {
  const AccountCarousel({
    required this.accounts,
    super.key,
    this.showOwnership = false,
  });

  final List<Account> accounts;
  final bool showOwnership;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: AppSpace.side.copyWith(top: AppSpace.xxs, bottom: AppSpace.xxs),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpace.xs,
          children: [
            for (final a in accounts)
              AccountCard(
                account: a,
                showOwnership: showOwnership,
                onTap: () => context.push(Routes.account(a.id)),
              ),
            _ConnectCard(onTap: () => context.push(Routes.connectAccount)),
          ],
        ),
      ),
    );
  }
}

/// El ancho crece con el texto del sistema para que el saldo no se encoja.
double _cardWidth(BuildContext context) =>
    156 * (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1.0, 1.7);

const _cardShape = RoundedSuperellipseBorder(borderRadius: AppRadius.objectAll);

/// Cuenta compacta: de quién es, cuánto hay y, si algo pasa, qué.
class AccountCard extends StatelessWidget {
  const AccountCard({
    required this.account,
    required this.onTap,
    super.key,
    this.showOwnership = false,
  });

  final Account account;
  final VoidCallback onTap;

  /// Marca lo del negocio (solo en la vista Todo).
  final bool showOwnership;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = account;
    final reconnect = a.status == ConnectionStatus.needsReconnect;
    final business = showOwnership && a.ownership == Ownership.business;
    return SizedBox(
      width: _cardWidth(context),
      child: Pressable(
        onTap: onTap,
        color: c.soft,
        shape: _cardShape,
        semanticLabel: Cop.spokenRow([
          a.spokenName,
          if (!a.isCard) a.spokenDetail,
          accountHolds(a, spoken: true),
          if (business) 'Negocio',
          if (reconnect) 'Permiso vencido',
        ]),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.sm + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AccountBadge(a, size: 34),
              const SizedBox(height: AppSpace.sm),
              Text(
                a.isCard ? a.nickname ?? a.institution : a.institution,
                style: AppTypography.strong.copyWith(color: c.ink),
              ),
              Text(
                reconnect
                    ? 'Permiso vencido'
                    : a.credit > 0
                    ? 'A tu favor'
                    : a.isCard
                    ? 'Debes'
                    : business
                    ? 'Negocio'
                    : a.kind.label,
                style: AppTypography.small.copyWith(
                  color: reconnect ? c.danger : c.inkMuted,
                  fontWeight: reconnect ? FontWeight.w600 : null,
                ),
              ),
              const Spacer(),
              const SizedBox(height: AppSpace.xs),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: MoneyText(
                  a.credit > 0
                      ? a.credit
                      : a.isCard
                      ? a.debt
                      : a.balance,
                  // Cada cuenta cuenta su propio cambio, no el de la vecina.
                  key: ValueKey(a.id),
                  color: reconnect ? c.inkMuted : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectCard extends StatelessWidget {
  const _ConnectCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: _cardWidth(context),
      child: Pressable(
        onTap: onTap,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.objectAll,
          side: BorderSide(color: c.line, width: 1.5),
        ),
        semanticLabel: 'Conectar otra cuenta',
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.sm + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(AppIcons.add, color: c.ink),
              const SizedBox(height: AppSpace.lg),
              Text(
                'Conectar otra cuenta',
                style: AppTypography.strong.copyWith(color: c.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
