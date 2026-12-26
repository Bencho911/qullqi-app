import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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

  /// El número del pago que se está anotando: reintentar no lo repite. Al
  /// quedar se estrena otro, porque el mismo pago más adelante es otro pago.
  RequestKey _payment = RequestKey();

  GroupsRepository get _repo => ref.read(groupsRepositoryProvider);
  DateTime get _now => ref.read(nowProvider);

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
    var done = const <Settlement>[];
    final ok = await runBusy(() async {
      done = await repo.settleAll(
        groupId: a.group.id,
        transfers: paid,
        requestId: _payment.of((
          a.group.id,
          [for (final t in paid) '${t.from} ${t.to} ${t.amount}'].join('\n'),
          // Con otras cuentas ya no es el mismo pago.
          [for (final s in a.payments) s.id].join('\n'),
        )),
      );
    }, failed: 'No pudimos anotar el pago. Las cuentas siguen como estaban.');
    if (!ok || !mounted) return;
    _payment = RequestKey();
    final t = paid.first;
    showUndo(
      context,
      paid.length == a.transfers.length
          ? 'Quedaron a mano en ${a.group.name}'
          : paid.length > 1
          ? 'Anotamos ${paid.length} pagos'
          : paidBackLine(a.person(t.from), a.person(t.to), t.amount),
      undo: () => repo.deleteSettlements({for (final s in done) s.id}),
      undone: 'Las cuentas de ${a.group.name} quedaron como estaban',
      failed: 'No pudimos deshacerlo. El pago sigue anotado.',
    );
  }

  Future<void> _openExpense(GroupAccount a, SharedExpense e) async {
    final delete = await showExpenseSheet(context, a, e, _now);
    if (!delete || !mounted) return;
    final repo = _repo;
    final ok = await runBusy(
      () => repo.deleteExpense(e.id),
      failed: 'No pudimos eliminar ${e.title}. Sigue en las cuentas.',
    );
    if (!ok || !mounted) return;
    showUndo(
      context,
      'Eliminamos ${e.title}',
      undo: () => repo.restoreExpense(e.id),
      undone: '${e.title} volvió a las cuentas',
      failed: 'No pudimos recuperar ${e.title}. Anótalo de nuevo.',
    );
  }

  Future<void> _openPayment(GroupAccount a, Settlement s) async {
    final delete = await showPaymentSheet(context, a, s, _now);
    if (!delete || !mounted) return;
    final repo = _repo;
    final ok = await runBusy(
      () => repo.deleteSettlements({s.id}),
      failed: 'No pudimos eliminar el pago. Sigue anotado.',
    );
    if (!ok || !mounted) return;
    showUndo(
      context,
      'Eliminamos el pago',
      undo: () => repo.restoreSettlements({s.id}),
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
    final group = a.group;
    final ok = await runBusy(
      () => repo.removeMember(groupId: group.id, personId: p.id),
      failed: 'No pudimos sacar a ${p.name}. Sigue en el grupo.',
    );
    if (!ok || !mounted) return;
    showUndo(
      context,
      'Sacamos a ${p.name} de ${group.name}',
      undo: () => repo.restoreMember(groupId: group.id, personId: p.id),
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
    // Quien ya estuvo es la misma persona, con lo que debe y lo que le deben.
    final back = group.formerNamed(name);
    final ok = await runBusy(
      () => back == null
          ? repo.addMember(groupId: group.id, name: name)
          : repo.restoreMember(groupId: group.id, personId: back.id),
      failed: 'No pudimos agregar a $name. Intenta de nuevo.',
    );
    if (!ok || !mounted) return;
    showToast(
      context,
      back == null
          ? 'Agregamos a $name a ${group.name}'
          : '${back.name} volvió a ${group.name}, con sus cuentas',
    );
  }

  Future<void> _delete(GroupAccount a) async {
    final name = a.group.name;
    if (!await confirmGroupDeletion(context, a) || !mounted) return;
    setState(() => _leaving = true);
    final ok = await runBusy(
      () => _repo.deleteGroup(a.group.id),
      failed: 'No pudimos eliminar $name. Sigue como estaba.',
    );
    if (!mounted) return;
    if (!ok) return setState(() => _leaving = false);
    showToast(context, 'Eliminamos $name');
    context.leave();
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
    return switch (accounts) {
      AsyncValue(hasValue: true) => AppPage(
        title: 'Grupo',
        showTitle: false,
        children: [
          StateView(
            mood: StateMood.nothing,
            title: 'Este grupo ya no existe',
            message: 'Puede que lo hayas eliminado.',
            actionLabel: 'Ver tus grupos',
            onAction: () => context.pushReplacement(Routes.groups),
          ),
        ],
      ),
      AsyncError() => AppPage(
        title: 'Grupo',
        showTitle: false,
        children: [
          LoadError(
            what: 'este grupo',
            onRetry: () => retryAll(ref, groupSources),
          ),
        ],
      ),
      _ => const AppPage.sky(
        title: 'Grupo',
        header: SkySkeleton(chart: AppSpace.section, ground: 84),
        children: [LoadingRows(what: 'este grupo')],
      ),
    };
  }

  Widget _page(GroupAccount a) {
    final id = a.group.id;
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
          loading: busy,
          onPressed: () => unawaited(context.push(Routes.addSharedExpense(id))),
        ),
      ),
      slivers: [
        GroupLog(
          a,
          now: ref.watch(nowProvider),
          onExpense: (e) => unawaited(_openExpense(a, e)),
          onPayment: (s) => unawaited(_openPayment(a, s)),
        ),
      ],
      children: [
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
            onAction: busy ? null : () => unawaited(_settleUp(a)),
            children: [
              RowGroup(
                children: [
                  for (final t in a.transfers)
                    _TransferRow(
                      a,
                      t,
                      onTap: () => unawaited(_settleOne(a, t)),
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
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final from = account.person(transfer.from);
    final to = account.person(transfer.to);
    return RowTile(
      leading: PersonAvatar.of(from.isMe ? to : from),
      title: owesLine(from, to, transfer.amount),
      semanticLabel: owesLine(from, to, transfer.amount, pesos: Cop.spoken),
      titleMaxLines: 3,
      actions: true,
      onTap: onTap,
    );
  }
}
