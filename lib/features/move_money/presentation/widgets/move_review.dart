import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/transactions/presentation/widgets/from_to.dart';

/// Lo último antes de mover la plata: cuánto, de dónde a dónde, cómo queda
/// cada cuenta y qué puede costar.
class MoveReview extends StatelessWidget {
  const MoveReview({
    required this.order,
    required this.onConfirm,
    required this.onEdit,
    super.key,
  });

  final MoveOrder order;
  final VoidCallback onConfirm;
  final VoidCallback onEdit;

  /// Las billeteras confirman al instante; los bancos, el mismo día.
  bool get _instant => {'nequi', 'daviplata'}.contains(order.from.id);

  @override
  Widget build(BuildContext context) {
    final o = order;
    final amount = Cop.format(o.amount);
    final paying = o.paysCard;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: paying ? 'Revisa antes de pagar' : 'Revisa antes de mover',
      child: AppPage.sky(
        title: paying ? 'Revisa antes de pagar' : 'Revisa antes de mover',
        header: Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.lg),
          child: Figure(
            label: paying ? 'Vas a pagar' : 'Vas a mover',
            value: o.amount,
            caption: _instant ? 'Llega al instante.' : 'Llega hoy mismo.',
          ),
        ),
        footer: ActionBar(
          primary: AppButton(
            label: paying ? 'Pagar $amount' : 'Mover $amount',
            onPressed: onConfirm,
          ),
          secondary: AppButton.text(
            label: 'Cambiar algo',
            expand: true,
            onPressed: onEdit,
          ),
        ),
        children: [
          const SizedBox(height: AppSpace.lg),
          FromTo(
            from: RouteEnd(
              label: paying ? 'Pagas con' : 'Sale de',
              account: o.from,
              note: 'Quedan ${Cop.format(o.fromAfter)}',
              spokenNote: 'Quedan ${Cop.spoken(o.fromAfter)}',
            ),
            to: RouteEnd(
              label: paying ? 'Pagas' : 'Llega a',
              account: o.to,
              note: !paying
                  ? 'Quedan ${Cop.format(o.toAfter)}'
                  : o.toAfter == 0
                  ? 'Quedas sin deuda'
                  : 'Quedas debiendo ${Cop.format(o.toAfter)}',
              spokenNote: !paying
                  ? 'Quedan ${Cop.spoken(o.toAfter)}'
                  : o.toAfter == 0
                  ? null
                  : 'Quedas debiendo ${Cop.spoken(o.toAfter)}',
            ),
          ),
          Section(
            title: 'Lo que puede costar',
            children: [
              FactList(
                children: [
                  FactRow.money(
                    paying
                        ? 'Inti no cobra por pagar'
                        : 'Inti no cobra por mover plata',
                    0,
                  ),
                  FactRow(
                    '4x1000 de ${o.from.institution}',
                    'Hasta ${Cop.format(o.gmf)}',
                  ),
                ],
              ),
              const SectionNote(
                'El 4x1000 es un impuesto que cobra el banco, menos en la '
                'cuenta que marcaste como exenta.',
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          TrustNote(
            o.amount >= highAmountThreshold
                ? 'Por ser un monto alto, confirmas con tu PIN de Inti.'
                : 'Confirmas con ${biometricsName(context)} o tu PIN. Inti '
                      'nunca ve las claves de tu banco.',
          ),
        ],
      ),
    );
  }
}

/// Mientras el banco responde. No se puede cerrar: la orden ya salió.
class MoveSending extends StatelessWidget {
  const MoveSending({required this.order, super.key});

  final MoveOrder order;

  @override
  Widget build(BuildContext context) {
    final amount = Cop.format(order.amount);
    return Scaffold(
      body: SafeArea(
        child: BusyView(
          title: order.paysCard
              ? 'Pagando $amount de tu ${order.to.shortName}'
              : 'Moviendo $amount a ${order.to.shortName}',
          message: 'No cierres Inti. Toma unos segundos.',
        ),
      ),
    );
  }
}
