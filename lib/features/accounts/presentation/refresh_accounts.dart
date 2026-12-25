import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// Pide los saldos de hoy y cuenta qué se actualizó de verdad. Si a un banco
/// se le venció el permiso, dice cuál falta en vez de "está al día".
Future<void> refreshAccounts(BuildContext context, WidgetRef ref) async {
  try {
    await ref.read(accountsRepositoryProvider).sync();
  } on Object {
    if (!context.mounted) return;
    showToast(
      context,
      'No pudimos actualizar tus cuentas. Ves los últimos saldos.',
      kind: ToastKind.failed,
    );
    return;
  }
  if (!context.mounted) return;
  final linked = (ref.read(accountsProvider).value ?? const <Account>[])
      .where((a) => !a.isManual)
      .toList();
  final expired = linked
      .where((a) => a.status == ConnectionStatus.needsReconnect)
      .toList();
  if (expired.isEmpty) {
    showToast(context, 'Actualizamos tus cuentas');
    return;
  }
  final missing = expired.length == 1
      ? 'Falta ${expired.single.institution}.'
      : 'Faltan ${expired.length}.';
  showToast(
    context,
    'Actualizamos ${linked.length - expired.length} de ${linked.length} '
    'cuentas. $missing',
    kind: ToastKind.info,
  );
}
