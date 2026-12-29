import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/app/freshness.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// De dónde salen las cifras de una cuenta y sus movimientos.
final List<ProviderBase<Object?>> accountSources = [
  accountsProvider,
  transactionsProvider,
];

/// Pide los saldos de hoy y cuenta qué se actualizó de verdad. Si a un banco
/// se le venció el permiso, dice cuál falta en vez de "está al día".
///
/// También vuelve a pedir lo que falló de [sources], las fuentes de la
/// pantalla: deslizar hacia abajo es lo que la persona hace cuando algo no
/// cargó.
Future<void> refreshAccounts(
  BuildContext context,
  WidgetRef ref, {
  required List<ProviderBase<Object?>> sources,
}) async {
  final String? missing;
  try {
    final (_, failed) = await (
      ref.read(accountsRepositoryProvider).sync(),
      retryFailed(ref, sources),
    ).wait;
    missing = failed;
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
  if (missing != null) {
    showToast(
      context,
      'No pudimos actualizar $missing. Ves lo último que guardamos.',
      kind: ToastKind.failed,
    );
    return;
  }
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
  final waiting = expired.length == 1
      ? 'Falta ${expired.single.institution}.'
      : 'Faltan ${expired.length}.';
  showToast(
    context,
    'Actualizamos ${linked.length - expired.length} de ${linked.length} '
    'cuentas. $waiting',
    kind: ToastKind.info,
  );
}
