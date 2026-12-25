import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// Pide el valor de hoy y cuenta qué se actualizó de verdad. Lo que se lleva a
/// mano no se actualiza solo, y lo que tiene el permiso vencido, tampoco.
Future<void> refreshInvestments(BuildContext context, WidgetRef ref) async {
  try {
    await ref.read(investmentsRepositoryProvider).sync();
  } on Object {
    if (!context.mounted) return;
    showToast(
      context,
      'No pudimos actualizar tus inversiones. Ves los últimos valores.',
      kind: ToastKind.failed,
    );
    return;
  }
  if (!context.mounted) return;
  final linked = (ref.read(investmentsProvider).value ?? const <Investment>[])
      .where((i) => !i.isManual)
      .toList();
  final expired = linked.where((i) => i.needsReconnect).toList();
  if (linked.isEmpty) {
    showToast(
      context,
      'Tus inversiones las llevas a mano: actualiza su valor en cada una.',
      kind: ToastKind.info,
    );
    return;
  }
  if (expired.isEmpty) {
    showToast(context, 'Actualizamos tus inversiones');
    return;
  }
  final missing = expired.length == 1
      ? 'Falta ${expired.single.place}.'
      : 'Faltan ${expired.length}.';
  showToast(
    context,
    'Actualizamos ${linked.length - expired.length} de ${linked.length} '
    'inversiones. $missing',
    kind: ToastKind.info,
  );
}
