import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';

/// Cuánto hay (o cuánto se debe) en una cuenta, en una frase corta.
String accountHolds(Account a) => a.isCard
    ? 'Debes ${Cop.format(a.debt)}'
    : 'Tienes ${Cop.format(a.balance)}';

/// Abre la lista de cuentas para elegir una, con lo que hay en cada una. Al
/// final deja agregar otra, para no salir a buscar dónde se hace. [extra] es
/// una respuesta que no es una cuenta ("Ya está en mis movimientos").
Future<String?> pickAccount(
  BuildContext context, {
  required String title,
  required List<Account> accounts,
  String? selected,
  PickOption<String>? extra,
}) {
  return pickFromSheet<String>(
    context,
    title: title,
    selected: selected,
    options: [
      for (final a in accounts)
        PickOption(
          value: a.id,
          title: a.shortName,
          subtitle: a.isCard ? 'Lo que debes' : a.secondaryLine,
          trailing: Cop.format(a.isCard ? a.debt : a.balance),
          leading: AccountBadge(a),
        ),
      ?extra,
    ],
    footer: Builder(
      builder: (context) => RowTile(
        leading: const LeadingIcon(AppIcons.add),
        title: 'Agregar una cuenta',
        subtitle: 'Un banco, una billetera o efectivo',
        onTap: () {
          final router = GoRouter.of(context);
          Navigator.of(context).pop();
          unawaited(router.push<void>(Routes.connectAccount));
        },
      ),
    ),
  );
}

/// Campo que muestra la cuenta elegida y abre el selector al tocarlo.
class AccountField extends StatelessWidget {
  const AccountField({
    required this.label,
    required this.account,
    required this.onTap,
    super.key,
    this.error,
    this.warning,
  });

  /// "Desde", "Hacia", "¿De qué cuenta salió?".
  final String label;
  final Account? account;
  final VoidCallback onTap;

  /// Problema que impide seguir (p. ej. saldo insuficiente al mover).
  final String? error;

  /// Aviso que no bloquea (p. ej. un gasto mayor que el saldo).
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final a = account;
    return PickField(
      label: label,
      value: a?.shortName ?? 'Elige una cuenta',
      placeholder: a == null,
      detail: a == null ? null : accountHolds(a),
      semanticValue: a == null
          ? 'Sin elegir'
          : '${a.spokenName}. ${a.isCard ? 'Debes' : 'Tienes'} '
                '${Cop.spoken(a.isCard ? a.debt : a.balance)}',
      leading: a == null ? const LeadingIcon(AppIcons.wallet) : AccountBadge(a),
      error: error,
      warning: warning,
      onTap: onTap,
    );
  }
}

/// Contenido de una pantalla que necesita al menos una cuenta: carga, error,
/// "aún no tienes cuentas" (con salida) o el contenido.
class AccountsGate extends ConsumerWidget {
  const AccountsGate({required this.builder, super.key, this.why});

  final Widget Function(List<Account> accounts) builder;

  /// Para qué hace falta una cuenta, si no hay ninguna ("Un gasto sale de una
  /// cuenta.").
  final String? why;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    value: ref.watch(accountsProvider),
    what: 'tus cuentas',
    onRetry: () => ref.invalidate(accountsProvider),
    builder: (accounts) =>
        accounts.isEmpty ? NoAccounts(why: why) : builder(accounts),
  );
}

/// Sin cuentas no hay de dónde sacar la plata: crea el efectivo en un toque o
/// lleva a conectar un banco. La pantalla que lo muestra sigue sola en cuanto
/// la cuenta existe.
class NoAccounts extends ConsumerStatefulWidget {
  const NoAccounts({super.key, this.why});

  final String? why;

  @override
  ConsumerState<NoAccounts> createState() => _NoAccountsState();
}

class _NoAccountsState extends ConsumerState<NoAccounts> with BusyAction {
  Future<void> _useCash() => runBusy(
    () => ref
        .read(accountsRepositoryProvider)
        .addManual(
          name: 'Efectivo',
          kind: AccountKind.cash,
          balance: 0,
          ownership: Ownership.personal,
        ),
    failed: 'No pudimos crear la cuenta de efectivo. Intenta de nuevo.',
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: StateView(
      title: '¿Dónde tienes la plata?',
      message:
          '${widget.why ?? 'Para esto hace falta una cuenta.'} Empieza con el '
          'efectivo que llevas o conecta tu banco.',
      actionLabel: busy ? 'Creando…' : 'Usar efectivo',
      onAction: busy ? null : _useCash,
      secondaryLabel: 'Conectar un banco',
      onSecondary: () => context.push(Routes.connectAccount),
    ),
  );
}
