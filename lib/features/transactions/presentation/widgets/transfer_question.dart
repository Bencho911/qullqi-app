import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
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
  });

  final Transaction transaction;
  final List<Account> accounts;

  @override
  Widget build(BuildContext context) {
    final income = transaction.kind == TransactionKind.income;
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
        TransferRoute(transaction: transaction, accounts: accounts),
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
/// muestra lo que dijo el banco.
class TransferRoute extends StatelessWidget {
  const TransferRoute({
    required this.transaction,
    required this.accounts,
    super.key,
  });

  final Transaction transaction;
  final List<Account> accounts;

  RouteEnd _end(String label, Account? account) => RouteEnd(
    label: label,
    account: account,
    unknown: 'No reconocemos la cuenta',
    note: account == null ? 'El banco dice “${transaction.title}”' : null,
  );

  @override
  Widget build(BuildContext context) {
    final guess = TransferGuess.of(transaction, accounts);
    return FromTo(
      from: _end('Salió de', guess.from),
      to: _end('Llegó a', guess.to),
    );
  }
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
