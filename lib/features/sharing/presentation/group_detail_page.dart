import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show NotifierProviderFamily, ProviderFamily;
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/ask_sheet.dart';
import 'package:inti/features/sharing/presentation/widgets/group_header.dart';
import 'package:inti/features/sharing/presentation/widgets/group_log.dart';
import 'package:inti/features/sharing/presentation/widgets/group_sheets.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// El número del pago que se está anotando en cada grupo. Reintentar no lo
/// repite; tampoco salir mientras se guarda, volver y anotarlo otra vez. Al
/// quedar se estrena otro, porque el mismo pago más adelante es otro pago.
final ProviderFamily<RequestKey, String> _paymentKeyProvider =
    Provider.family<RequestKey, String>((ref, groupId) => RequestKey());

/// Cuántas cosas se están guardando o deshaciendo en cada grupo. Va con el
/// grupo y no con la pantalla: quien sale mientras se anota un pago y vuelve a
/// entrar encuentra las filas quietas, y no lo anota otra vez.
final NotifierProviderFamily<_Saving, int, String> _savingProvider =
    NotifierProvider.family<_Saving, int, String>(_Saving.new);

class _Saving extends Notifier<int> {
  _Saving(this.groupId);

  final String groupId;

  @override
  int build() => 0;

  Future<void> during(Future<void> Function() save) async {
    // Al cerrar la sesión se olvida, también a la mitad.
    if (ref.mounted) state++;
    try {
      await save();
    } finally {
      if (ref.mounted) state--;
    }
  }
}

/// Un grupo: cómo vas tú, quién le debe a quién y en qué se ha ido la plata.
class GroupDetailPage extends ConsumerStatefulWidget {
  const GroupDetailPage({required this.id, super.key});

  final String id;

  @override
  ConsumerState<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends ConsumerState<GroupDetailPage>
    with BusyAction<GroupDetailPage> {
  /// Lo último que se vio: al eliminar el grupo, la pantalla sale mostrando
  /// esto y no un "ya no existe".
  GroupAccount? _last;
  bool _leaving = false;

  GroupsRepository get _repo => ref.read(groupsRepositoryProvider);
  _Saving get _saving => ref.read(_savingProvider(widget.id).notifier);
  DateTime get _now => ref.read(nowProvider);

  /// [runBusy] para lo de este grupo, también si se sale de la pantalla.
  Future<bool> _save(
    Future<void> Function() action, {
    required String failed,
    bool inTurn = false,
  }) {
    final saving = _saving;
    return runBusy(() => saving.during(action), failed: failed, inTurn: inTurn);
  }

  /// Todos los pagos que faltan, o uno solo si es el único.
  Future<void> _settleUp(GroupAccount a) async {
    if (a.transfers.length == 1) {
      await _settleOne(a, a.transfers.single);
      return;
    }
    final paid = await pickPaidTransfers(context, a);
    if (paid != null && mounted) await _settle(a, paid);
  }

  Future<void> _settleOne(GroupAccount a, Transfer t) async {
    final choice = await showTransferSheet(context, a, t);
    if (!mounted) return;
    switch (choice) {
      case TransferChoice.paid:
        await _settle(a, [t]);
      case TransferChoice.remind:
        await shareText(
          context,
          ref,
          groupReminder(a.group, a.person(t.from), t.amount),
          copied: 'Copiamos el recordatorio',
        );
      case null:
        break;
    }
  }

  Future<void> _settle(GroupAccount a, List<Transfer> paid) async {
    final repo = _repo;
    final saving = _saving;
    final request = ref.read(_paymentKeyProvider(a.group.id));
    // Cómo quedó se dice aunque ya no esté en esta pantalla.
    final lasting = lastingContext(context);
    var done = const <Settlement>[];
    final ok = await _save(() async {
      done = await repo.settleAll(
        groupId: a.group.id,
        transfers: paid,
        requestId: request.of((
          a.group.id,
          [for (final t in paid) '${t.from} ${t.to} ${t.amount}'].join('\n'),
          // Con otras cuentas ya no es el mismo pago.
          [for (final s in a.payments) s.id].join('\n'),
        )),
      );
    }, failed: 'No pudimos anotar el pago. Las cuentas siguen como estaban.');
    if (!ok) return;
    request.renew();
    if (!lasting.mounted) return;
    final t = paid.first;
    showUndo(
      lasting,
      paid.length == a.transfers.length
          ? 'Quedaron a mano en ${a.group.name}'
          : paid.length > 1
          ? 'Anotamos ${paid.length} pagos'
          : paidBackLine(a.person(t.from), a.person(t.to), t.amount),
      undo: () => saving.during(
        () => repo.deleteSettlements({for (final s in done) s.id}),
      ),
      undone: 'Las cuentas de ${a.group.name} quedaron como estaban',
      failed: 'No pudimos deshacerlo. El pago sigue anotado.',
    );
  }

  Future<void> _openExpense(GroupAccount a, SharedExpense e) async {
    final delete = await showExpenseSheet(context, a, e, _now);
    if (!delete || !mounted) return;
    final repo = _repo;
    final saving = _saving;
    final lasting = lastingContext(context);
    final ok = await _save(
      () => repo.deleteExpense(e.id),
      failed: 'No pudimos eliminar ${e.title}. Sigue en las cuentas.',
      inTurn: true,
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'Eliminamos ${e.title}',
      undo: () => saving.during(() => repo.restoreExpense(e.id)),
      undone: '${e.title} volvió a las cuentas',
      failed: 'No pudimos recuperar ${e.title}. Anótalo de nuevo.',
    );
  }

  Future<void> _openPayment(GroupAccount a, Settlement s) async {
    final delete = await showPaymentSheet(context, a, s, _now);
    if (!delete || !mounted) return;
    final repo = _repo;
    final saving = _saving;
    final lasting = lastingContext(context);
    final ok = await _save(
      () => repo.deleteSettlements({s.id}),
      failed: 'No pudimos eliminar el pago. Sigue anotado.',
      inTurn: true,
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'Eliminamos el pago',
      undo: () => saving.during(() => repo.restoreSettlements({s.id})),
      undone: 'El pago volvió a las cuentas',
      failed: 'No pudimos recuperar el pago. Anótalo de nuevo.',
    );
  }

  Future<void> _options(GroupAccount a) async {
    final choice = await showGroupOptions(context, a);
    if (!mounted) return;
    switch (choice) {
      case GroupOption.people:
        await _people(a);
      case GroupOption.delete:
        await _delete(a);
      case null:
        break;
    }
  }

  Future<void> _people(GroupAccount a) async {
    final choice = await showGroupPeople(context, a);
    if (!mounted) return;
    switch (choice) {
      case AddPerson():
        await _addPerson(a.group);
      case RemovePerson(:final person):
        await _removePerson(a, person);
      case null:
        break;
    }
  }

  Future<void> _removePerson(GroupAccount a, Person p) async {
    if (!await confirmRemoval(context, a, p) || !mounted) return;
    final repo = _repo;
    final saving = _saving;
    final lasting = lastingContext(context);
    final group = a.group;
    final ok = await _save(
      () => repo.removeMember(groupId: group.id, personId: p.id),
      failed: 'No pudimos sacar a ${p.name}. Sigue en el grupo.',
      inTurn: true,
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'Sacamos a ${p.name} de ${group.name}',
      undo: () => saving.during(
        () => repo.restoreMember(groupId: group.id, personId: p.id),
      ),
      undone: '${p.name} sigue en ${group.name}',
      failed: 'No pudimos deshacerlo. Agrega a ${p.name} de nuevo.',
    );
  }

  Future<void> _addPerson(SharedGroup group) async {
    const other = 'Si es otra persona, agrégale el apellido.';
    var name = '';
    final suggested = <String>{};
    final confirmed = await askInSheet(
      context,
      title: '¿A quién agregas a ${group.name}?',
      label: 'Nombre',
      value: '',
      done: 'Agregar al grupo',
      capitalization: TextCapitalization.words,
      onChanged: (v) => name = v,
      suggestions:
          [
            // Primero quienes ya estuvieron: suelen ser quienes vuelven.
            for (final p in group.former) p.name,
            ...ref.read(knownPeopleProvider),
          ].where((n) {
            return group.memberNamed(n) == null && suggested.add(nameKey(n));
          }).toList(),
      validate: (v) {
        if (v.length < 2) return 'Escribe un nombre de al menos 2 letras.';
        if (isMyself(v)) return 'Tú ya estás. Escribe el de otra persona.';
        final there = group.memberNamed(v);
        return there == null ? null : 'Ya está ${there.name}. $other';
      },
      help: (v) {
        final back = group.formerNamed(v);
        return back == null
            ? null
            : '${back.name} ya estuvo en ${group.name}: vuelve con sus '
                  'cuentas. $other';
      },
      discard: (
        title: '¿Salir sin agregar a nadie?',
        message: 'El nombre que escribiste no queda en ${group.name}.',
        confirm: 'Salir sin agregar',
      ),
    );
    if (!confirmed || !mounted) return;
    final repo = _repo;
    final lasting = lastingContext(context);
    // Quien ya estuvo es la misma persona, con lo que debe y lo que le deben.
    final back = group.formerNamed(name);
    final ok = await _save(
      () => back == null
          ? repo.addMember(groupId: group.id, name: name)
          : repo.restoreMember(groupId: group.id, personId: back.id),
      failed: 'No pudimos agregar a $name. Intenta de nuevo.',
      inTurn: true,
    );
    if (!ok || !lasting.mounted) return;
    showToast(
      lasting,
      back == null
          ? 'Agregamos a $name a ${group.name}'
          : '${back.name} volvió a ${group.name}, con sus cuentas',
    );
  }

  Future<void> _delete(GroupAccount a) async {
    final name = a.group.name;
    if (!await confirmGroupDeletion(context, a) || !mounted) return;
    final lasting = lastingContext(context);
    setState(() => _leaving = true);
    final ok = await _save(
      () => _repo.deleteGroup(a.group.id),
      failed: 'No pudimos eliminar $name. Sigue como estaba.',
      inTurn: true,
    );
    if (ok && lasting.mounted) showToast(lasting, 'Eliminamos $name');
    if (!mounted || (ok && context.leaveGone())) return;
    setState(() => _leaving = false);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(groupAccountsProvider);
    final found = accounts.value
        ?.where((a) => a.group.id == widget.id)
        .firstOrNull;
    if (found != null) _last = found;
    final account = found ?? (_leaving ? _last : null);
    if (account != null) return _page(account);
    return MissingPage(
      title: 'Grupo',
      what: 'este grupo',
      value: accounts,
      onRetry: () => retryAll(ref, groupSources),
      skeleton: const SkySkeleton(chart: AppSpace.section, ground: 84),
      gone: groupGone(context),
    );
  }

  Widget _page(GroupAccount a) {
    final id = a.group.id;
    final saving = busy || ref.watch(_savingProvider(id)) > 0;
    return AppPage.sky(
      title: a.group.name,
      actions: [
        CircleButton(
          icon: AppIcons.more,
          tooltip: 'Opciones de ${a.group.name}',
          onTap: () => unawaited(_options(a)),
        ),
      ],
      header: GroupHeader(a),
      footer: ActionBar(
        primary: AppButton(
          label: 'Agregar gasto',
          // Anotar un pago o eliminar algo también se ve aquí mientras tarda.
          loading: saving,
          onPressed: () => unawaited(context.push(Routes.addSharedExpense(id))),
        ),
      ),
      slivers: [
        GroupLog(
          a,
          now: ref.watch(nowProvider),
          // Mientras se guarda algo no se puede eliminar otra cosa.
          onExpense: saving ? null : (e) => unawaited(_openExpense(a, e)),
          onPayment: saving ? null : (s) => unawaited(_openPayment(a, s)),
        ),
      ],
      children: [
        FreshnessNotice(groupSources),
        if (a.expenses.isEmpty)
          const Section(
            title: 'Empieza por un gasto',
            first: true,
            children: [
              SectionNote(
                'Anota quién pagó y entre quiénes se reparte. Inti saca las '
                'cuentas de quién le debe a quién.',
              ),
            ],
          )
        else if (a.transfers.isNotEmpty)
          Section(
            title: 'Quién le debe a quién',
            first: true,
            action: 'Quedar a mano',
            onAction: saving ? null : () => unawaited(_settleUp(a)),
            children: [
              RowGroup(
                children: [
                  for (final t in a.transfers)
                    _TransferRow(
                      a,
                      t,
                      // Tocarla otra vez mientras se anota la pagaría dos.
                      onTap: saving ? null : () => unawaited(_settleOne(a, t)),
                    ),
                ],
              ),
            ],
          ),
        if (a.log.isNotEmpty)
          Section(
            title: a.payments.isEmpty ? 'Gastos' : 'Gastos y pagos',
            first: a.transfers.isEmpty,
            children: const [],
          ),
      ],
    );
  }
}

/// "Laura te debe $30.000", con lo que se puede hacer.
class _TransferRow extends StatelessWidget {
  const _TransferRow(this.account, this.transfer, {required this.onTap});

  final GroupAccount account;
  final Transfer transfer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final from = account.person(transfer.from);
    final to = account.person(transfer.to);
    return RowTile(
      leading: PersonAvatar.of(from.isMe ? to : from),
      title: owesLine(from, to, transfer.amount),
      semanticLabel: owesLine(from, to, transfer.amount, pesos: Cop.spoken),
      // El monto va al final: un nombre muy largo no lo puede cortar.
      titleMaxLines: 8,
      actions: true,
      onTap: onTap,
    );
  }
}
