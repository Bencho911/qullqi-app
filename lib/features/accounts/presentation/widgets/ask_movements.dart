import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// Al pasar una cuenta a Personal o a Negocio, pregunta si también pasan los
/// [count] movimientos que ya tiene. `null` si se cierra sin responder: no se
/// cambia nada.
Future<bool?> askMovements(
  BuildContext context, {
  required Account account,
  required Ownership to,
  required int count,
}) {
  final one = count == 1;
  final why = _whatIfTheyStay(account, to, one: one, count: count);
  return showAppSheet<bool>(
    context,
    title: one
        ? '¿Pasamos también su movimiento?'
        : '¿Pasamos también sus $count movimientos?',
    builder: (context) => Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            why,
            semanticsLabel: Cop.spokenIn(why),
            style: AppTypography.body.copyWith(color: context.colors.inkMuted),
          ),
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: one ? 'Sí, también ese' : 'Sí, los $count',
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton.secondary(
            label: 'Solo los nuevos',
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    ),
  );
}

String _whatIfTheyStay(
  Account a,
  Ownership to, {
  required bool one,
  required int count,
}) {
  final name = a.shortName;
  return switch ((to, one)) {
    (Ownership.business, true) =>
      '$name tiene 1 movimiento personal. Si se queda ahí, el negocio muestra '
          'esta plata, pero no de dónde salió.',
    (Ownership.business, false) =>
      '$name tiene $count movimientos personales. Si se quedan ahí, el negocio '
          'muestra esta plata, pero no de dónde salió.',
    (Ownership.personal, true) =>
      '$name tiene 1 movimiento del negocio. Si se queda ahí, sigue contando '
          'en la ganancia y el IVA del negocio.',
    (Ownership.personal, false) =>
      '$name tiene $count movimientos del negocio. Si se quedan ahí, siguen '
          'contando en la ganancia y el IVA del negocio.',
  };
}

/// Cómo quedó: "Nequi y sus 11 movimientos ahora son del negocio".
///
/// [movements] son los que pasaron con la cuenta y [all], los que tenía.
String ownerChanged(
  Account a,
  Ownership to, {
  required int movements,
  required int all,
}) {
  final name = a.shortName;
  final business = to == Ownership.business;
  if (movements > 0) {
    final moved = movements == 1
        ? 'su movimiento'
        : 'sus $movements movimientos';
    return '$name y $moved ahora son '
        '${business ? 'del negocio' : 'personales'}';
  }
  final now = '$name ahora es ${business ? 'del negocio' : 'personal'}';
  return all == 0 ? now : '$now. Lo de antes sigue en ${a.ownership.label}';
}

/// Cómo queda al deshacerlo.
String ownerRestored(Account a, {required int movements}) {
  final name = a.shortName;
  final business = a.ownership == Ownership.business;
  if (movements == 0) {
    return '$name vuelve a ser ${business ? 'del negocio' : 'personal'}';
  }
  return '$name y ${movements == 1 ? 'su movimiento' : 'sus movimientos'} '
      'vuelven a ser ${business ? 'del negocio' : 'personales'}';
}
