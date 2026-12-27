import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

/// "Vence en 12 días", "Pagado"… Lo mismo en la lista y en la hoja.
String paymentLinkState(PaymentLink l, DateTime now) {
  final status = l.statusAt(now);
  return switch (status) {
    PaymentLinkStatus.active ||
    PaymentLinkStatus.expired => Dates.dueLabel(l.expiresAt, now),
    PaymentLinkStatus.paid || PaymentLinkStatus.cancelled => status.label,
  };
}

/// Lo que se le manda al cliente.
String paymentLinkText(PaymentLink l) =>
    'Hola. Este es el enlace de ${l.concept} por ${Cop.format(l.amount)}: '
    '${l.url}';

/// Un enlace de cerca: compartirlo o desactivarlo.
Future<void> showPaymentLink(
  BuildContext context,
  WidgetRef ref,
  PaymentLink link,
) async {
  final repo = ref.read(paymentLinksRepositoryProvider);
  final deactivate = await showAppSheet<bool>(
    context,
    title: link.concept,
    builder: (_) => _LinkSheet(link),
  );
  if (deactivate != true || !context.mounted) return;
  // No hay vuelta atrás: quien lo tenga ya no puede usarlo.
  final sure = await confirmDestructive(
    context,
    title: '¿Desactivar este enlace?',
    message:
        'Quien ya lo tenga no va a poder usarlo. Si lo necesitas de nuevo, '
        'creas otro.',
    confirmLabel: 'Desactivar enlace',
  );
  if (!sure || !context.mounted) return;
  final ok = await runOrExplain(
    context,
    () => repo.cancel(link.id),
    failed: 'No pudimos desactivar el enlace. Sigue activo.',
  );
  if (ok && context.mounted) showToast(context, 'Desactivamos el enlace');
}

class _LinkSheet extends ConsumerWidget {
  const _LinkSheet(this.link);

  final PaymentLink link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final l = link;
    final now = ref.watch(nowProvider);
    final active = l.statusAt(now) == PaymentLinkStatus.active;
    final dated = active || l.statusAt(now) == PaymentLinkStatus.expired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactList(
          children: [
            FactRow.money('Valor', l.amount),
            if (l.client != null) FactRow('Cliente', l.client!),
            FactRow(
              dated ? paymentLinkState(l, now) : 'Estado',
              dated ? Dates.day(l.expiresAt, now) : paymentLinkState(l, now),
            ),
          ],
        ),
        if (active) ...[
          const SizedBox(height: AppSpace.sm),
          Padding(
            padding: AppSpace.side,
            child: ColoredBox(
              color: c.soft,
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.md),
                // Una dirección partida no se puede dictar ni comprobar.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l.url,
                    style: AppTypography.strong.copyWith(color: c.ink),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          const TrustNote(
            '$paymentLinksNotYet. Tu cliente te paga como siempre.',
            icon: AppIcons.info,
          ),
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpace.xs,
              children: [
                Builder(
                  builder: (button) => AppButton(
                    label: 'Compartir enlace',
                    icon: AppIcons.share,
                    onPressed: () async {
                      final shared = await shareText(
                        button,
                        ref,
                        paymentLinkText(l),
                        copied: 'Copiamos el enlace',
                      );
                      // Si no se pudo, la hoja se queda para decirlo.
                      if (shared && context.mounted) context.finish();
                    },
                  ),
                ),
                AppButton.text(
                  label: 'Desactivar enlace',
                  color: c.danger,
                  expand: true,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
