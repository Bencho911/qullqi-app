import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';

/// Pregunta a qué cuenta entró, o de cuál salió, plata del negocio.
///
/// Primero van las del negocio, pero también las personales: a muchos les
/// pagan a su propio Nequi. Con el negocio oculto, solo las que se ven.
/// Devuelve `null` si se cierra sin elegir.
///
/// La pantalla que la usa debe observar `accountsProvider`, para que las
/// cuentas ya estén cargadas al tocar.
Future<Account?> askAccount(
  BuildContext context,
  WidgetRef ref, {
  required String title,
}) async {
  final List<Account> all;
  try {
    await ref.read(accountsProvider.future);
    all = ref.read(visibleAccountsProvider).requireValue;
  } on Object {
    if (!context.mounted) return null;
    showToast(
      context,
      'No pudimos cargar tus cuentas. Intenta de nuevo.',
      kind: ToastKind.failed,
    );
    ref.invalidate(accountsProvider);
    return null;
  }
  if (!context.mounted) return null;
  final money = all.where((a) => !a.isCard);
  final accounts = [
    ...money.where((a) => a.ownership == Ownership.business),
    ...money.where((a) => a.ownership == Ownership.personal),
  ];
  final id = await pickAccount(context, title: title, accounts: accounts);
  if (id == null || !context.mounted) return null;
  // La que se acaba de agregar desde la lista no estaba en la de antes.
  final now = ref.read(visibleAccountsProvider).value ?? all;
  return now.where((a) => a.id == id).firstOrNull;
}
