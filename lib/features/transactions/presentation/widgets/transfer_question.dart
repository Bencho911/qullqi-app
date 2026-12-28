import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';
import 'package:inti/features/transactions/presentation/widgets/from_to.dart';

/// "¿Pasaste esta plata entre tus cuentas?", con las dos a la vista. Se
/// responde con [TransferAnswer].
class TransferQuestion extends StatelessWidget {
  const TransferQuestion({
    required this.transaction,
    required this.accounts,
    super.key,
    this.known = true,
    this.other,
    this.onPick,
  });

  final Transaction transaction;
  final List<Account> accounts;

  /// Ver [TransferRoute].
  final bool known;
  final Account? other;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final income = transaction.comesIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppSpace.side.copyWith(
            top: AppSpace.lg,
            bottom: AppSpace.lg,
          ),
          child: Semantics(
            header: true,
            child: Text(
              '¿Pasaste esta plata entre tus cuentas?',
              style: AppTypography.title.copyWith(color: context.colors.ink),
            ),
          ),
        ),
        TransferRoute(
          transaction: transaction,
          accounts: accounts,
          known: known,
          other: other,
          onPick: onPick,
        ),
        SectionNote(
          'Si es un traslado, no cuenta como ${income ? 'ingreso' : 'gasto'}: '
          'esa plata sigue siendo tuya.',
          padding: AppSpace.side.copyWith(top: AppSpace.lg),
        ),
      ],
    );
  }
}

/// Las dos cuentas de un traslado que ya pasó. Si no se reconoce una, se
/// muestra lo que dijo el banco y se puede elegir.
class TransferRoute extends StatelessWidget {
  const TransferRoute({
    required this.transaction,
    required this.accounts,
    super.key,
    this.known = true,
    this.other,
    this.onPick,
  });

  final Transaction transaction;
  final List<Account> accounts;

  /// Ya llegaron las cuentas: si una no está, es que ya no está en Inti.
  final bool known;

  /// La otra cuenta, si la persona la acaba de elegir. Si no, la que se
  /// reconoce.
  final Account? other;

  /// Abre la lista para decir cuál es la otra cuenta. `null` si no se puede
  /// cambiar (lo hizo la persona desde Inti).
  final VoidCallback? onPick;

  static const String _notYet = 'Todavía no sabemos cuál';

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final guess = TransferGuess.of(t, accounts);
    final other = this.other ?? guess.otherThan(t);
    final own = accounts.where((a) => a.id == t.accountId).firstOrNull;
    final amount = Cop.format(t.amount);
    final otherEnd = RouteEnd(
      label: t.comesIn ? 'Salió de' : 'Llegó a',
      account: other,
      unknown: known ? 'No reconocemos la cuenta' : _notYet,
      note: other == null
          // Lo que escribió la persona no lo dijo ningún banco.
          ? t.source == TransactionSource.manual
                ? null
                : 'El banco dice «${t.title}»'
          : other.isManual && t.source != TransactionSource.inti
          ? t.comesIn
                ? 'La llevas a mano: le restamos $amount'
                : 'La llevas a mano: le sumamos $amount'
          : null,
      onPick: onPick,
    );
    final ownEnd = RouteEnd(
      label: t.comesIn ? 'Llegó a' : 'Salió de',
      account: own,
      unknown: known ? 'Una cuenta que ya no está en Inti' : _notYet,
    );
    return FromTo(
      from: t.comesIn ? otherEnd : ownEnd,
      to: t.comesIn ? ownEnd : otherEnd,
    );
  }
}

/// Pregunta cuál fue la otra cuenta de un traslado. `null` si se cierra sin
/// elegir.
Future<Account?> pickTransferAccount(
  BuildContext context,
  WidgetRef ref, {
  required Transaction transaction,
  Account? current,
}) async {
  List<Account> others() => [
    for (final a
        in ref.read(visibleAccountsProvider).value ?? const <Account>[])
      if (a.id != transaction.accountId) a,
  ];
  final id = await pickAccount(
    context,
    title: transaction.comesIn ? '¿De dónde salió?' : '¿A dónde llegó?',
    accounts: others(),
    selected: current?.id,
  );
  if (id == null || !context.mounted) return null;
  // Se miran otra vez: pudo agregarla desde la misma lista.
  return others().where((a) => a.id == id).firstOrNull;
}

/// Las dos respuestas, fijas al pie.
class TransferAnswer extends StatelessWidget {
  const TransferAnswer({
    required this.income,
    required this.onAnswer,
    super.key,
    this.saving,
    this.locked = false,
  });

  /// Entró plata: si no es un traslado, es un ingreso.
  final bool income;

  /// La respuesta que se está guardando; `null` si ninguna.
  final bool? saving;

  /// No recibe toques: todavía se guarda la anterior.
  final bool locked;
  final void Function({required bool isTransfer}) onAnswer;

  @override
  Widget build(BuildContext context) => AbsorbPointer(
    absorbing: locked,
    child: ActionBar(
      primary: AppButton(
        label: 'Sí, es un traslado',
        loading: saving ?? false,
        loadingLabel: 'Guardando…',
        onPressed: () => onAnswer(isTransfer: true),
      ),
      secondary: AppButton.secondary(
        label: income ? 'No, fue un ingreso' : 'No, fue un gasto',
        loading: saving == false,
        loadingLabel: 'Guardando…',
        onPressed: () => onAnswer(isTransfer: false),
      ),
    ),
  );
}
