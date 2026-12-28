import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/account_owner.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/ask_movements.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Ajustes de una cuenta o tarjeta: de quién es, si se puede mover plata
/// desde ella, actualizarla y quitarla.
class AccountSettings extends ConsumerStatefulWidget {
  const AccountSettings({
    required this.account,
    required this.onRemoved,
    super.key,
  });

  final Account account;

  /// Ya no está en Inti.
  final VoidCallback onRemoved;

  @override
  ConsumerState<AccountSettings> createState() => _AccountSettingsState();
}

enum _Doing { payments, refresh, remove }

class _AccountSettingsState extends ConsumerState<AccountSettings>
    with BusyAction {
  /// Qué se está haciendo, para mostrar el avance en su fila.
  _Doing? _doing;

  /// Lo que se acaba de elegir en el interruptor: responde al dedo, no al
  /// banco. Si falla, vuelve solo.
  bool? _payments;

  Account get a => widget.account;

  AccountsRepository get _repo => ref.read(accountsRepositoryProvider);

  Future<bool> _run(
    _Doing what,
    Future<void> Function() action, {
    required String failed,
  }) async {
    // Actualizar dos veces seguidas es lo mismo que una. Lo demás se decidió
    // aparte: espera a que termine lo que haya.
    final again = what == _Doing.refresh;
    if (busy && again) return false;
    setState(() => _doing = what);
    final ok = await runBusy(action, failed: failed, inTurn: !again);
    if (mounted && _doing == what) setState(() => _doing = null);
    return ok;
  }

  Future<void> _togglePayments(bool enable) async {
    if (_payments != null) return;
    if (enable) {
      final sure = await confirmIdentity(
        context,
        reason:
            'Para permitir mover plata desde ${a.shortName}. Después, cada '
            'traslado también te pide confirmar.',
      );
      if (!sure || !mounted) return;
    }
    // Cómo quedó se dice aunque ya no esté en esta pantalla.
    final lasting = lastingContext(context);
    setState(() => _payments = enable);
    final ok = await _run(
      _Doing.payments,
      () => _repo.setPaymentsEnabled(a.id, enabled: enable),
      failed: 'No pudimos cambiar el permiso. Sigue como estaba.',
    );
    if (mounted) setState(() => _payments = null);
    if (!ok || !lasting.mounted) return;
    showToast(
      lasting,
      enable
          ? 'Ya puedes mover plata desde ${a.shortName}'
          : 'Ya no se puede mover plata desde ${a.shortName}',
    );
  }

  Future<void> _pickOwner() async {
    final before = a.ownership;
    final picked = await pickFromSheet<Ownership>(
      context,
      title: '¿Es personal o del negocio?',
      selected: before,
      options: const [
        PickOption(
          value: Ownership.personal,
          title: 'Personal',
          subtitle: 'Cuenta en lo tuyo',
        ),
        PickOption(
          value: Ownership.business,
          title: 'Negocio',
          subtitle: 'Cuenta en lo del negocio',
        ),
      ],
    );
    if (picked == null || picked == before || !mounted) return;
    final List<Transaction> all;
    try {
      all =
          ref.read(transactionsProvider).value ??
          await ref.read(transactionsProvider.future);
    } on Object {
      // Sin verlos no se sabría qué queda del otro lado.
      if (!mounted) return;
      showToast(
        context,
        'No pudimos ver los movimientos de ${a.shortName}. Sigue como estaba.',
        kind: ToastKind.failed,
      );
      return;
    }
    if (!mounted) return;
    final mine = movementsWith(a, all);
    final along = mine.isEmpty
        ? false
        : await askMovements(
            context,
            account: a,
            to: picked,
            count: mine.length,
          );
    if (along == null || !mounted) return;
    final owner = ref.read(accountOwnerProvider);
    final ids = {if (along) ...mine.map((t) => t.id)};
    await changeAndTell(
      context,
      () => owner.change(a.id, from: before, to: picked, movements: ids),
      done: ownerChanged(a, picked, movements: ids.length, all: mine.length),
      undo: () => owner.change(a.id, from: picked, to: before, movements: ids),
      undone: ownerRestored(a, movements: ids.length),
      failed: 'No pudimos cambiarla. Sigue como estaba.',
    );
  }

  Future<void> _remove() async {
    if (_doing == _Doing.remove) return;
    final name = a.shortName;
    final kept = a.isCard
        ? 'Tu tarjeta sigue igual en ${a.institution}.'
        : 'Tu plata sigue en ${a.institution}.';
    final sure = await confirmDestructive(
      context,
      title: a.isManual ? '¿Eliminar $name?' : '¿Quitar $name?',
      message: a.isManual
          ? 'Se borra su saldo de ${Cop.format(a.balance)} y deja de contar en '
                'tu patrimonio. Se quedan los movimientos que ya registraste.'
          : 'Dejas de ver ${a.isCard ? 'lo que debes' : 'su saldo'} y los '
                'movimientos nuevos. Se quedan los que ya tienes. $kept',
      confirmLabel: a.isManual ? 'Eliminar $name' : 'Quitar $name',
    );
    if (!sure || !mounted) return;
    final lasting = lastingContext(context);
    final ok = await _run(
      _Doing.remove,
      () => _repo.remove(a.id),
      failed: a.isManual
          ? 'No pudimos eliminar $name. Sigue aquí.'
          : 'No pudimos quitar $name. Sigue conectada.',
    );
    if (!ok || !lasting.mounted) return;
    showToast(lasting, a.isManual ? 'Eliminamos $name' : 'Quitamos $name');
    if (mounted) widget.onRemoved();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final expired = a.status == ConnectionStatus.needsReconnect;
    final business = a.ownership == Ownership.business;
    final payments = _payments ?? a.paymentsEnabled;
    final removing = _doing == _Doing.remove;
    final (remove, consequence) = a.isManual
        ? ('Eliminar', 'Deja de contar en tu patrimonio')
        : ('Quitar', 'Se acaba el permiso que le diste a Inti');
    final removeNote = removing
        ? (a.isManual ? 'Eliminando…' : 'Quitando…')
        : consequence;
    return Section(
      title: a.isCard ? 'Ajustes de la tarjeta' : 'Ajustes de la cuenta',
      children: [
        RowGroup(
          children: [
            if (!a.isCard && !a.isManual)
              SwitchTile(
                leading: const LeadingIcon(AppIcons.transfer),
                title: 'Permitir mover plata',
                subtitle: expired
                    ? 'Primero reconecta la cuenta.'
                    : payments
                    ? 'Siempre te pedimos confirmar que eres tú.'
                    : 'Por ahora Inti solo ve el saldo y los movimientos.',
                value: payments,
                onChanged: expired ? null : _togglePayments,
              ),
            if (ref.watch(currentUserProvider).hasBusiness)
              RowTile(
                leading: LeadingIcon(
                  business ? AppIcons.business : AppIcons.person,
                ),
                title: business ? 'Es del negocio' : 'Es personal',
                subtitle: 'En qué parte de tu plata cuenta',
                trailing: const _PickMark(),
                showChevron: false,
                onTap: _pickOwner,
              ),
            if (a.isManual)
              RowTile(
                leading: const LeadingIcon(AppIcons.import),
                title: 'Importar un extracto',
                subtitle: 'Trae los movimientos del archivo de tu banco',
                onTap: () => context.push(Routes.importStatementTo(a.id)),
              )
            else
              RowTile(
                leading: const LeadingIcon(AppIcons.syncing),
                title: 'Actualizar ahora',
                subtitle: _doing == _Doing.refresh
                    ? 'Actualizando…'
                    : 'También puedes deslizar hacia abajo',
                showChevron: false,
                trailing: _doing == _Doing.refresh ? const _Spinner() : null,
                // Si falla, `refreshAccounts` ya lo explica.
                onTap: () => _run(
                  _Doing.refresh,
                  () => refreshAccounts(context, ref, sources: accountSources),
                  failed: 'No pudimos actualizar. Ves los últimos saldos.',
                ),
              ),
            RowTile(
              leading: LeadingIcon(
                a.isManual ? AppIcons.delete : AppIcons.disconnect,
                tint: Tint(c.dangerInk, c.dangerSoft),
              ),
              title: '$remove ${a.shortName}',
              subtitle: removeNote,
              semanticLabel: '$remove ${a.spokenName}. $removeNote',
              showChevron: false,
              trailing: removing ? const _Spinner() : null,
              onTap: _remove,
            ),
          ],
        ),
      ],
    );
  }
}

class _PickMark extends StatelessWidget {
  const _PickMark();

  @override
  Widget build(BuildContext context) =>
      Icon(AppIcons.pick, size: AppSize.iconSm, color: context.colors.inkMuted);
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: AppSize.iconSm,
    child: CircularProgressIndicator(strokeWidth: 2.4),
  );
}
