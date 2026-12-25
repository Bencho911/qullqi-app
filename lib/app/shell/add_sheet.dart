import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Hoja del "+": lo que se puede hacer con la plata, de lo más frecuente a lo
/// ocasional.
Future<void> showAddSheet(BuildContext context, WidgetRef ref) async {
  final hasBusiness = ref.read(currentUserProvider).hasBusiness;
  final route = await showAppSheet<String>(
    context,
    title: '¿Qué quieres hacer?',
    builder: (context) => _AddMenu(hasBusiness: hasBusiness),
  );
  if (route != null && context.mounted) await context.push(route);
}

class _AddMenu extends StatelessWidget {
  const _AddMenu({required this.hasBusiness});

  final bool hasBusiness;

  @override
  Widget build(BuildContext context) {
    void open(String route) => Navigator.of(context).pop(route);
    final big = [
      _BigAction(
        icon: AppIcons.expense,
        label: 'Registrar gasto',
        onTap: () => open(Routes.addExpense),
      ),
      _BigAction(
        icon: AppIcons.income,
        label: 'Registrar ingreso',
        onTap: () => open(Routes.addIncome),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppSpace.side.copyWith(
            top: AppSpace.xxs,
            bottom: AppSpace.sm,
          ),
          child: isLargeText(context)
              ? Column(spacing: AppSpace.xs, children: big)
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpace.sm,
                    children: [for (final b in big) Expanded(child: b)],
                  ),
                ),
        ),
        RowGroup(
          children: [
            RowTile(
              leading: const LeadingIcon(AppIcons.transfer),
              title: 'Mover plata',
              subtitle: 'Entre tus cuentas o para pagar una tarjeta',
              onTap: () => open(Routes.moveMoney),
            ),
            RowTile(
              leading: const LeadingIcon(AppIcons.split),
              title: 'Dividir una cuenta',
              subtitle: 'Cuánto pone cada persona',
              onTap: () => open(Routes.splitBill),
            ),
            if (hasBusiness)
              RowTile(
                leading: const LeadingIcon(AppIcons.invoice),
                title: 'Registrar factura',
                subtitle: 'Lo que un cliente te debe',
                onTap: () => open(Routes.newInvoice),
              ),
            RowTile(
              leading: const LeadingIcon(AppIcons.scan),
              title: 'Escanear factura',
              subtitle: 'Leemos el valor, el comercio y el NIT',
              onTap: () => open(Routes.scanReceipt),
            ),
            RowTile(
              leading: const LeadingIcon(AppIcons.import),
              title: 'Importar extracto',
              subtitle: 'El PDF, Excel o CSV que descargas de tu banco',
              onTap: () => open(Routes.importStatement),
            ),
          ],
        ),
      ],
    );
  }
}

/// Las dos acciones de todos los días: grandes, sin leer explicaciones.
class _BigAction extends StatelessWidget {
  const _BigAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      color: c.action,
      shape: const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppRadius.object + 4)),
      ),
      semanticLabel: label,
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: c.onAction, size: AppSize.iconLg),
              const SizedBox(height: AppSpace.lg),
              Text(
                label,
                style: AppTypography.strong.copyWith(color: c.onAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
