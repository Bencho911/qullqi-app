import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/move_money/domain/card_amounts.dart';
import 'package:inti/features/move_money/domain/move.dart';

/// Primer paso: cuánto, de dónde y a dónde. Si va a una tarjeta, el valor se
/// elige a un toque.
class MoveForm extends StatelessWidget {
  const MoveForm({
    required this.from,
    required this.to,
    required this.digits,
    required this.problem,
    required this.tried,
    required this.now,
    required this.onDigits,
    required this.onAmount,
    required this.onFrom,
    required this.onTo,
    required this.onReview,
    super.key,
  });

  final Account? from;
  final Account? to;
  final String digits;

  /// Lo que falta o está mal; `null` si se puede seguir.
  final MoveProblem? problem;

  /// Ya se intentó seguir: lo que falta se muestra.
  final bool tried;
  final DateTime now;

  /// Lo que se escribe en el teclado.
  final ValueChanged<String> onDigits;

  /// El valor de una opción; 0 para escribir otro.
  final ValueChanged<int> onAmount;
  final VoidCallback onFrom;
  final VoidCallback onTo;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final paying = to?.isCard ?? false;
    final amount = AmountInput.value(digits);
    final p = problem;
    // Lo que falta se dice al intentar seguir; lo que está mal, de una vez.
    final missing =
        p == MoveProblem.noAmount || p == MoveProblem.missingAccount;
    final text = p == null || (missing && !tried)
        ? null
        : moveProblemMessage(p, from: from, to: to);
    final onSource =
        (p?.blocksSource ?? false) || p == MoveProblem.insufficientFunds;
    return KeypadPage(
      title: paying ? 'Pagar tarjeta' : 'Mover plata',
      amount: AmountDisplay(
        label: paying ? '¿Cuánto vas a pagar?' : '¿Cuánto vas a mover?',
        digits: digits,
        note: paying ? _dueNote(to!, amount) : null,
        error: onSource || p == MoveProblem.missingAccount ? null : text,
      ),
      belowAmount: paying
          ? _CardAmounts(card: to!, amount: amount, onAmount: onAmount)
          : null,
      fields: [
        AccountField(
          label: paying ? 'Pagas con' : 'Desde',
          account: from,
          error: onSource
              ? text
              : tried && from == null
              ? 'Elige de dónde sale la plata.'
              : null,
          onTap: onFrom,
        ),
        if (from != null) _SourceFix(account: from!, problem: p),
        const RowDivider(),
        AccountField(
          label: paying ? 'Pagas' : 'Hacia',
          account: to,
          error: tried && to == null ? 'Elige a dónde va la plata.' : null,
          onTap: onTo,
        ),
        if (!paying && (from?.balance ?? 0) > 0 && !(p?.blocksSource ?? false))
          _MoveAll(balance: from!.balance, amount: amount, onAmount: onAmount),
      ],
      keypad: AmountKeypad(digits: digits, onChanged: onDigits),
      action: AppButton(label: 'Revisar', onPressed: onReview),
    );
  }

  /// Cuándo vence y, si no se paga todo, qué pasa con el resto.
  String? _dueNote(Account card, int amount) {
    final due = card.paymentDue;
    final minimum = cardAmounts(card)[CardAmount.minimum];
    final parts = [
      if (due != null) '${Dates.dueLabel(due, now)}.',
      if (minimum != null && amount == minimum)
        'Lo que no pagues sigue cobrando intereses.',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }
}

/// Pago total, pago mínimo u otro valor, cada uno con su monto.
class _CardAmounts extends StatelessWidget {
  const _CardAmounts({
    required this.card,
    required this.amount,
    required this.onAmount,
  });

  final Account card;
  final int amount;
  final ValueChanged<int> onAmount;

  @override
  Widget build(BuildContext context) {
    final options = cardAmounts(card);
    final chosen = options.entries.where((e) => e.value == amount).firstOrNull;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Cuánto pagar',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: AppSpace.side,
        child: Row(
          spacing: AppSpace.xs,
          children: [
            for (final MapEntry(key: option, :value) in options.entries)
              AppChip(
                label: '${option.label} ${Cop.format(value)}',
                semanticLabel: '${option.spoken}: ${Cop.spoken(value)}',
                selected: option == chosen?.key,
                exclusive: true,
                onSky: true,
                onTap: () {
                  Haptics.select();
                  onAmount(value);
                },
              ),
            AppChip(
              label: CardAmount.other.label,
              selected: chosen == null,
              exclusive: true,
              onSky: true,
              onTap: () {
                Haptics.select();
                if (chosen != null) onAmount(0);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// El saldo completo de la cuenta, a un toque.
class _MoveAll extends StatelessWidget {
  const _MoveAll({
    required this.balance,
    required this.amount,
    required this.onAmount,
  });

  final int balance;
  final int amount;
  final ValueChanged<int> onAmount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(top: AppSpace.xs),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: AppChip(
        label: 'Mover todo el saldo',
        selected: amount == balance,
        onTap: () {
          Haptics.select();
          onAmount(balance);
        },
      ),
    ),
  );
}

/// Cómo arreglar una cuenta desde la que aún no se puede mover plata.
class _SourceFix extends StatelessWidget {
  const _SourceFix({required this.account, required this.problem});

  final Account account;
  final MoveProblem? problem;

  @override
  Widget build(BuildContext context) {
    final (label, route) = switch (problem) {
      MoveProblem.sourceDisconnected => (
        'Reconectar ${account.institution}',
        Routes.reconnect(account.id),
      ),
      MoveProblem.paymentsNotEnabled => (
        'Permitirlo en ${account.institution}',
        Routes.account(account.id),
      ),
      _ => (null, null),
    };
    if (label == null) {
      // Un respiro entre el mensaje y la línea.
      return SizedBox(height: problem == null ? 0 : AppSpace.xs);
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        // El botón trae su aire: su texto queda en el margen.
        padding: const EdgeInsets.only(left: AppSpace.xs),
        child: AppButton.text(
          label: label,
          onPressed: () => context.push(route!),
        ),
      ),
    );
  }
}
