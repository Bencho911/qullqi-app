import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// Cómo terminó. Dice siempre dónde quedó la plata; si no se sabe, lo dice y
/// no deja repetir a ciegas.
class MoveResultView extends StatelessWidget {
  const MoveResultView({
    required this.order,
    required this.result,
    required this.onDone,
    required this.onRetry,
    required this.onSeeAccount,
    super.key,
  });

  final MoveOrder order;
  final MoveResult result;
  final VoidCallback onDone;
  final VoidCallback onRetry;

  /// Abre la cuenta de donde salía la plata.
  final VoidCallback onSeeAccount;

  (StateMood, String, String) _words() {
    final o = order;
    final paying = o.paysCard;
    final amount = Cop.format(o.amount);
    final bank = o.from.institution;
    final to = o.to.shortName;
    final notMoved = paying ? 'No se pagó la tarjeta' : 'No se movió la plata';
    final reason = result.reason == null ? '' : '${result.reason} ';
    return switch (result.status) {
      MoveStatus.done => (
        StateMood.success,
        paying ? 'Tarjeta pagada' : 'Plata movida',
        !paying
            ? '$amount ya están en $to.'
            : o.toAfter == 0
            ? 'Quedaste sin deuda en tu $to.'
            : 'Sigues debiendo ${Cop.format(o.toAfter)} en tu $to.',
      ),
      MoveStatus.pending => (
        StateMood.waiting,
        paying ? 'Tu pago va en camino' : 'Tu plata va en camino',
        paying
            ? '$bank recibió la orden. Hoy mismo queda en tu $to.'
            : '$bank recibió la orden. Hoy mismo llegan $amount a $to.',
      ),
      MoveStatus.rejected => (
        StateMood.error,
        notMoved,
        '${reason}No salió plata de tu cuenta: puedes intentar de nuevo o usar '
            'otra.',
      ),
      MoveStatus.notSent => (
        StateMood.error,
        notMoved,
        '${reason}La orden no alcanzó a salir del teléfono. En $bank todo '
            'sigue igual.',
      ),
      MoveStatus.unknown => (
        StateMood.nothing,
        paying ? 'No sabemos si se pagó' : 'No sabemos si se movió',
        'Perdimos la respuesta de $bank. Antes de repetirlo, mira tu saldo: '
            'había ${Cop.format(o.from.balance)}. Si bajó, la plata ya salió.',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (mood, title, message) = _words();
    final status = result.status;
    final moved = status == MoveStatus.done || status == MoveStatus.pending;
    return AppPage.sky(
      title: title,
      modal: true,
      header: const SizedBox.shrink(),
      footer: status == MoveStatus.unknown
          ? ActionBar(
              primary: AppButton(
                label: 'Ver ${order.from.shortName}',
                onPressed: onSeeAccount,
              ),
              secondary: AppButton.text(
                label: 'Cerrar',
                expand: true,
                onPressed: onDone,
              ),
            )
          : status.canRetry
          ? ActionBar(
              primary: AppButton(
                label: 'Intentar de nuevo',
                onPressed: onRetry,
              ),
              secondary: AppButton.text(
                label: 'Cerrar',
                expand: true,
                onPressed: onDone,
              ),
            )
          : ActionBar(
              primary: AppButton(label: 'Listo', onPressed: onDone),
            ),
      children: [
        Semantics(
          liveRegion: true,
          child: StateView(mood: mood, title: title, message: message),
        ),
        if (moved) _Receipt(order: order, result: result),
      ],
    );
  }
}

/// El comprobante: lo que habría que decirle al banco si algo no cuadra.
class _Receipt extends StatelessWidget {
  const _Receipt({required this.order, required this.result});

  final MoveOrder order;
  final MoveResult result;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Comprobante',
    children: [
      FactList(
        children: [
          FactRow.money(order.paysCard ? 'Pagaste' : 'Moviste', order.amount),
          FactRow('Desde', order.from.shortName),
          if (order.paysCard)
            FactRow('Tarjeta', order.to.shortName.replaceFirst('Tarjeta ', ''))
          else
            FactRow('Hacia', order.to.shortName),
          FactRow('Cuándo', whenLabel(result.when, result.when)),
          RowTile(
            title: result.reference,
            subtitle: 'Número del comprobante',
            semanticLabel: 'Copiar el número del comprobante',
            showChevron: false,
            trailing: Icon(AppIcons.copy, color: context.colors.inkMuted),
            onTap: () {
              unawaited(
                Clipboard.setData(ClipboardData(text: result.reference)),
              );
              showToast(context, 'Copiamos el número');
            },
          ),
        ],
      ),
      const SizedBox(height: AppSpace.md),
    ],
  );
}
