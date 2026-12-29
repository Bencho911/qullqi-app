import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/commitments/domain/commitment.dart';

/// Lo que se responde cuando el gasto ya está anotado.
const String _alreadyThere = 'ya-esta';

/// "Ya lo pagué": pregunta de qué cuenta salió, anota el gasto y cierra el pago
/// de este mes. Si el banco ya trajo el gasto, solo lo cierra.
///
/// Devuelve `true` si quedó pagado. Se puede deshacer desde donde la persona
/// haya quedado. [onChosen] avisa que ya dijo con qué y empieza a guardarse.
Future<bool> settlePayment(
  BuildContext context,
  WidgetRef ref,
  Commitment c, {
  VoidCallback? onChosen,
}) async {
  final payments = ref.read(commitmentPaymentsProvider);
  final root = lastingContext(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final List<Account> all;
  try {
    await ref.read(accountsProvider.future);
    all = ref.read(visibleAccountsProvider).requireValue;
  } on Object {
    if (root.mounted) {
      showToast(
        root,
        'No pudimos cargar tus cuentas. Intenta de nuevo.',
        kind: ToastKind.failed,
      );
    }
    return false;
  }
  if (!context.mounted) return false;
  final accounts = [
    ...all.where((a) => a.ownership == c.ownership),
    ...all.where((a) => a.ownership != c.ownership),
  ];
  final id = await pickAccount(
    context,
    title: '¿Con qué lo pagaste?',
    accounts: accounts,
    extra: const PickOption(
      value: _alreadyThere,
      title: 'Ya está en mis movimientos',
      subtitle: 'No anotamos otro gasto: solo lo marcamos como pagado',
      leading: LeadingIcon(AppIcons.transactions),
    ),
  );
  if (id == null || !root.mounted) return false;
  // La que se acaba de agregar desde la lista no estaba en la de antes.
  final now = container.read(accountsProvider).value ?? accounts;
  final from = now.where((a) => a.id == id).firstOrNull;
  if (from == null && id != _alreadyThere) return false;
  onChosen?.call();
  return await changeAndTell(
    root,
    () => payments.pay(c, from: from),
    done: from == null
        ? '${c.title}: pagado'
        : from.isCard
        ? 'Anotamos ${Cop.format(c.amount)} en ${from.shortName}'
        : 'Salieron ${Cop.format(c.amount)} de ${from.shortName}',
    undo: () => payments.reopen([c]),
    undone: '${c.title} sigue por pagar',
    failed: 'No pudimos registrar el pago. ${c.title} sigue por pagar.',
  );
}
