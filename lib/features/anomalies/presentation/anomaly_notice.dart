import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/notifications/presentation/dismiss_notice.dart';

/// Por qué un cobro llama la atención y qué se puede hacer. Inti no reclama
/// por la persona: dice a quién hablarle. Si el duplicado no era tal, aquí
/// mismo se aclara.
class AnomalyNotice extends ConsumerWidget {
  const AnomalyNotice({required this.anomaly, super.key, this.institution});

  final Anomaly anomaly;

  /// Banco de la cuenta, para decir a quién hablarle.
  final String? institution;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = anomaly;
    final bank = institution ?? 'tu banco';
    final twin = a.twin;
    final other = twin == null
        ? 'Hay otro cobro igual muy cerca.'
        : 'Hay otro igual el ${Dates.dayMonth(twin.date)} a las '
              '${Dates.time(twin.date)}.';
    return switch (a.kind) {
      AnomalyKind.duplicate => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InlineNotice(
            tone: MessageTone.warning,
            icon: AppIcons.copy,
            title: 'Puede estar cobrado dos veces',
            message:
                '$other Si solo compraste una vez, pídele a $bank que te '
                'devuelva uno.',
            actionLabel: twin == null ? null : 'Ver el otro cobro',
            onAction: twin == null
                ? null
                : () => context.push(Routes.transaction(twin.id)),
          ),
          Padding(
            // El texto del botón queda en el margen.
            padding: const EdgeInsetsDirectional.only(
              start: AppSpace.gutter - AppSpace.sm,
            ),
            child: AppButton.text(
              label: NoticeDismissal.twoPurchases.label,
              icon: AppIcons.check,
              onPressed: () => unawaited(
                dismissNotice(
                  context,
                  ref,
                  id: anomalyNoticeId(a),
                  how: NoticeDismissal.twoPurchases,
                ),
              ),
            ),
          ),
        ],
      ),
      AnomalyKind.unusual => InlineNotice(
        tone: MessageTone.warning,
        title: 'Más alto de lo normal',
        message:
            'Aquí sueles gastar ${Cop.format(a.reference!)}. Si no reconoces '
            'este cobro, avísale a $bank cuanto antes.',
      ),
      AnomalyKind.bankFee => InlineNotice(
        icon: AppIcons.bank,
        title: 'Es un cobro de $bank',
        message:
            'No es una compra. Pregunta si te lo pueden quitar: a veces basta '
            'con pedirlo.',
      ),
    };
  }
}
