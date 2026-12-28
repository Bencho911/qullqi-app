import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/widgets/account_row.dart';
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';

/// De quién es la plata y qué se autoriza.
class AccountConsent extends StatelessWidget {
  const AccountConsent({
    required this.bank,
    required this.ownership,
    required this.onOwnership,
    required this.payments,
    required this.onPayments,
    required this.accepted,
    required this.onAccepted,
    required this.tried,
    required this.onConnect,
    super.key,
  });

  final Institution bank;
  final Ownership ownership;
  final ValueChanged<Ownership> onOwnership;
  final bool payments;
  final ValueChanged<bool> onPayments;
  final bool accepted;
  final ValueChanged<bool> onAccepted;

  /// Ya se intentó seguir: los faltantes se marcan.
  final bool tried;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Conectar ${bank.name}',
    subtitle: 'Inti le pide permiso a ${bank.name} para mostrarte tu plata.',
    footer: ActionBar(
      primary: AppButton(label: 'Conectar ${bank.name}', onPressed: onConnect),
    ),
    children: [
      PermissionFacts(
        sees: 'Tu saldo y tus movimientos.',
        cannot: bank.supportsPayments
            ? 'Ver tu clave. Tampoco mover plata, si no lo permites abajo.'
            : 'Ver tu clave ni mover tu plata.',
        revoke:
            'En la cuenta, abajo, toca «Quitar ${bank.name}». Cuando quieras.',
      ),
      const SizedBox(height: AppSpace.lg),
      OwnershipField(value: ownership, onChanged: onOwnership),
      if (bank.supportsPayments) ...[
        const SizedBox(height: AppSpace.md),
        SwitchTile(
          title: 'Permitir mover plata',
          subtitle:
              'Opcional. Para pagar tarjetas y pasar plata entre tus '
              'cuentas. Siempre te pedimos confirmar que eres tú.',
          value: payments,
          onChanged: onPayments,
        ),
      ],
      const SizedBox(height: AppSpace.xs),
      ConsentField(
        source: bank.name,
        value: accepted,
        onChanged: onAccepted,
        error: tried && !accepted
            ? 'Marca la autorización para continuar.'
            : null,
      ),
    ],
  );
}

/// Renovar el permiso: lo de siempre, sin volver a preguntar.
class ReconnectAccount extends ConsumerWidget {
  const ReconnectAccount({
    required this.account,
    required this.onConnect,
    super.key,
  });

  final Account account;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = account;
    final name = a.institution;
    return AppPage(
      title: 'Reconectar $name',
      subtitle:
          'Venció el permiso. ${a.isCard ? 'Ves el dato' : 'Ves el saldo'} '
          '${dataAge(a.lastSync, ref.watch(nowProvider))}.',
      modal: true,
      footer: ActionBar(
        note: Text(
          'Al reconectar autorizas a Inti a seguir consultando tu información '
          'en $name.',
          style: AppTypography.small.copyWith(color: context.colors.inkMuted),
        ),
        primary: AppButton(label: 'Reconectar $name', onPressed: onConnect),
      ),
      children: [
        RowGroup(
          children: [
            RowTile(
              leading: const LeadingIcon(AppIcons.show),
              title: 'Es el mismo permiso de antes',
              subtitle:
                  'Ver ${a.isCard ? 'lo que debes' : 'tu saldo'} y tus '
                  'movimientos.',
            ),
            const RowTile(
              leading: LeadingIcon(AppIcons.lock),
              title: 'Inti no ve tu clave',
              subtitle: 'Ni la pide ni la guarda.',
            ),
          ],
        ),
      ],
    );
  }
}

/// Quedó conectada: la cuenta como se ve desde ahora.
class AccountConnected extends ConsumerWidget {
  const AccountConnected({
    required this.account,
    required this.title,
    required this.message,
    super.key,
    this.onAnother,
    this.onUse,
  });

  final Account? account;
  final String title;
  final String message;

  /// Volver a la lista para conectar otro banco.
  final VoidCallback? onAnother;

  /// Volver con ella a lo que la estaba esperando (un gasto a medio escribir).
  final VoidCallback? onUse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = account;
    final fresh = onAnother != null;
    final byHand = a == null || !fresh
        ? null
        : (ref.watch(accountsProvider).value ?? const <Account>[])
              .where(
                (o) =>
                    o.isManual &&
                    o.isCard == a.isCard &&
                    namesBank(o.institution, a.institution),
              )
              .firstOrNull;
    void see() => context.finishTo(Routes.account(a!.id));
    final (label, action) = onUse != null
        ? ('Usar esta cuenta', onUse!)
        : fresh && a != null
        ? ('Ver la cuenta', see)
        : ('Listo', () => context.finish());
    return ConnectOutcome(
      state: StateView(
        mood: StateMood.success,
        title: title,
        message: message,
        extra: a == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AccountRow(
                    account: a,
                    now: ref.watch(nowProvider),
                    onTap: onUse ?? see,
                  ),
                  if (byHand != null)
                    AlreadyByHand(
                      title:
                          '¿Es la misma ${byHand.shortName} que llevas a mano?',
                      onSee: () =>
                          unawaited(context.push(Routes.account(byHand.id))),
                    ),
                ],
              ),
        actionLabel: label,
        onAction: action,
        secondaryLabel: fresh && onUse == null ? 'Conectar otro banco' : null,
        onSecondary: onAnother,
      ),
    );
  }
}
