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
/// ocasional, y al final, junto al pulgar, lo que se crea una vez y queda.
Future<void> showAddSheet(BuildContext context, WidgetRef ref) async {
  final hasBusiness = ref.read(currentUserProvider).hasBusiness;
  final open = GoRouter.of(context).state.uri;
  final route = await showAppSheet<String>(
    context,
    title: '¿Qué quieres hacer?',
    builder: (context) => _AddMenu(
      hasBusiness: hasBusiness,
      creations: _Creation.startingFrom(open),
    ),
  );
  if (route != null && context.mounted) await context.push(route);
}

/// Lo que se crea desde el "+".
enum _Creation {
  budget('Presupuesto', 'Crear un presupuesto', Routes.budgetEditor),
  goal('Meta', 'Crear una meta', Routes.newGoal),
  account('Cuenta', 'Agregar una cuenta', Routes.connectAccount);

  _Creation(this.label, this.spoken, this.route);

  /// Debajo de "Crear".
  final String label;

  /// Completo, como lo dice el resto de la app: el lector lo oye solo.
  final String spoken;
  final String route;

  /// Todas, primero la de lo que está abierto ([open], una pestaña).
  static List<_Creation> startingFrom(Uri open) {
    final first = switch (open.path) {
      Routes.accounts => account,
      Routes.planning when '$open' == Routes.goals => goal,
      _ => budget,
    };
    return [first, ...values.where((c) => c != first)];
  }
}

class _AddMenu extends StatelessWidget {
  const _AddMenu({required this.hasBusiness, required this.creations});

  final bool hasBusiness;
  final List<_Creation> creations;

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
          // Lado a lado; con letra grande o en un teléfono muy angosto, una
          // debajo de otra: "Registrar" no se parte.
          child: LayoutBuilder(
            builder: (context, box) {
              final each = (box.maxWidth - AppSpace.sm) / 2;
              return isLargeText(context) ||
                      big.any((b) => !b.fitsIn(context, each))
                  ? Column(spacing: AppSpace.xs, children: big)
                  : IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpace.sm,
                        children: [for (final b in big) Expanded(child: b)],
                      ),
                    );
            },
          ),
        ),
        RowGroup(
          children: [
            RowTile(
              leading: const LeadingIcon(AppIcons.transfer),
              title: 'Mover plata',
              subtitle: 'Entre tus cuentas o para pagar tarjetas',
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
              subtitle: 'El PDF, Excel o CSV de tu banco',
              onTap: () => open(Routes.importStatement),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.xs),
        const FieldLabel('Crear'),
        Padding(
          padding: AppSpace.side,
          child: Wrap(
            spacing: AppSpace.xs,
            // El chip mide menos que su área táctil; con letra grande la llena.
            runSpacing: isLargeText(context) ? AppSpace.xs : 0,
            children: [
              for (final c in creations)
                AppChip(
                  label: c.label,
                  semanticLabel: c.spoken,
                  onTap: () => open(c.route),
                ),
            ],
          ),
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

  static const double _padding = AppSpace.md;
  static const double _gap = AppSpace.xs;

  /// Si en [width] cabe entera la palabra más larga del nombre.
  bool fitsIn(BuildContext context, double width) =>
      longestWord(context, label, AppTypography.strong) <=
      width - _padding * 2 - AppSize.iconLg - _gap;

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
          padding: const EdgeInsets.all(_padding),
          child: Row(
            spacing: _gap,
            children: [
              Icon(icon, color: c.onAction, size: AppSize.iconLg),
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.strong.copyWith(color: c.onAction),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
