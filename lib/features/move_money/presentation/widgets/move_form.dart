import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/format/sentences.dart';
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
    required this.loading,
    required this.online,
    required this.now,
    required this.onDigits,
    required this.onAmount,
    required this.onFrom,
    required this.onTo,
    required this.onReview,
    required this.onReload,
    super.key,
  });

  final Account? from;
  final Account? to;
  final String digits;

  /// Lo que falta o está mal; `null` si se puede seguir.
  final MoveProblem? problem;

  /// Ya se intentó seguir: lo que falta se muestra.
  final bool tried;

  /// Las cuentas todavía no llegan. El monto se puede ir escribiendo.
  final bool loading;

  /// Sin internet no se mueve plata: se dice desde aquí y no después del PIN.
  final bool online;
  final DateTime now;

  /// Lo que se escribe en el teclado.
  final ValueChanged<String> onDigits;

  /// El valor de una opción; 0 para escribir otro.
  final ValueChanged<int> onAmount;
  final VoidCallback onFrom;
  final VoidCallback onTo;
  final VoidCallback onReview;

  /// Volver a pedir las cuentas, si se demoran.
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final paying = to?.isCard ?? false;
    final amount = AmountInput.value(digits);
    final p = loading ? null : problem;
    // Lo que falta se dice al intentar seguir; lo que está mal, de una vez.
    final missing =
        p == MoveProblem.noAmount || p == MoveProblem.missingAccount;
    final text = p == null || (missing && !tried)
        ? null
        : moveProblemMessage(p, from: from, to: to);
    final onSource =
        (p?.blocksSource ?? false) || p == MoveProblem.insufficientFunds;
    final onDestination = p?.blocksDestination ?? false;
    final onAccounts =
        onSource || onDestination || p == MoveProblem.missingAccount;
    return KeypadPage(
      title: paying ? 'Pagar tarjeta' : 'Mover plata',
      amount: AmountDisplay(
        label: paying ? '¿Cuánto vas a pagar?' : '¿Cuánto vas a mover?',
        digits: digits,
        note: paying ? _dueNote(to!, amount) : _allNote(from, amount),
        // Que no hay internet ya lo dice la franja del pie.
        warning: online
            ? null
            : 'Puedes dejarlo listo y ${paying ? 'pagar' : 'mover la plata'} '
                  'cuando vuelva el internet.',
        error: onAccounts ? null : text,
      ),
      belowAmount: paying
          ? _CardAmounts(card: to!, amount: amount, onAmount: onAmount)
          : null,
      fields: loading
          ? [
              Semantics(
                label: 'Cargando tus cuentas',
                liveRegion: true,
                child: SkeletonRows(count: 2, onRetry: onReload),
              ),
            ]
          : [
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
                error: onDestination
                    ? text
                    : tried && to == null
                    ? 'Elige a dónde va la plata.'
                    : null,
                onTap: onTo,
              ),
              if (!paying &&
                  (from?.balance ?? 0) > 0 &&
                  !(p?.blocksSource ?? false) &&
                  !onDestination)
                _MoveAll(
                  balance: from!.balance,
                  amount: amount,
                  onAmount: onAmount,
                ),
            ],
      keypad: AmountKeypad(digits: digits, onChanged: onDigits),
      action: AppButton(label: 'Revisar', onPressed: onReview),
    );
  }

  /// Cuándo vence y, si no se paga todo, qué pasa con el resto.
  String? _dueNote(Account card, int amount) {
    final due = card.paymentDue;
    if (card.minimumCovered) {
      final left = due == null
          ? null
          : daysBetween(now, due) < 0
          ? 'El resto ya cobra intereses.'
          : 'El resto, hasta el ${Dates.day(due, now)} sin intereses.';
      return sentences(['Ya cubriste el mínimo.', ?left]);
    }
    final total = cardAmounts(card)[CardAmount.total] ?? 0;
    final note = sentences([
      if (due != null && total > 0) '${Dates.dueLabel(due, now)}.',
      if (amount > 0 && amount < total)
        'Lo que no pagues sigue cobrando intereses.',
    ]);
    return note.isEmpty ? null : note;
  }

  /// Al mover todo, qué se deja o qué puede faltar para el 4x1000.
  String? _allNote(Account? from, int amount) {
    final balance = from?.balance ?? 0;
    final most = allButGmf(balance);
    if (balance <= 0 || most == balance) return null;
    if (amount == most) {
      return 'Dejamos ${Cop.format(balance - most)} para el 4x1000.';
    }
    if (amount == balance) {
      return 'Si te cobran el 4x1000, no quedaría con qué pagarlo.';
    }
    return null;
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

/// El saldo a un toque, dejando lo del 4x1000: sin eso el banco puede
/// rechazarlo por unos pesos. Quien tiene la cuenta exenta lo mueve completo.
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
  Widget build(BuildContext context) {
    final most = allButGmf(balance);
    final all = amount == most || amount == balance;
    AppChip chip(String label, int value) => AppChip(
      label: label,
      selected: amount == value,
      onTap: () {
        Haptics.select();
        onAmount(value);
      },
    );
    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.xs),
      child: Wrap(
        spacing: AppSpace.xs,
        runSpacing: isLargeText(context) ? AppSpace.xs : 0,
        children: [
          chip('Mover todo el saldo', most),
          if (all && most != balance) chip('Moverlo completo', balance),
        ],
      ),
    );
  }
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
