import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/net_figure.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';
import 'package:inti/features/sharing/presentation/widgets/sheet_parts.dart';

/// Deudas entre personas: quién te debe, a quién le debes y cuánto.
class PersonDebtsPage extends ConsumerStatefulWidget {
  const PersonDebtsPage({super.key});

  @override
  ConsumerState<PersonDebtsPage> createState() => _PersonDebtsPageState();
}

enum _DebtAction { settle, remind, reopen, delete }

class _PersonDebtsPageState extends ConsumerState<PersonDebtsPage>
    with BusyAction<PersonDebtsPage> {
  Future<void> _open(PersonDebt d) async {
    final action = await _showDebtSheet(context, d, ref.read(nowProvider));
    if (action == null || !mounted) return;
    final repo = ref.read(debtsRepositoryProvider);
    final mine = d.direction == DebtDirection.theyOweMe;
    switch (action) {
      case _DebtAction.remind:
        await shareText(
          context,
          ref,
          debtReminder(d),
          copied: 'Copiamos el recordatorio',
        );
      case _DebtAction.settle:
        await _change(
          () => repo.markSettled(d.id),
          done: mine
              ? '${d.person} te pagó ${Cop.format(d.amount)}'
              : 'Le pagaste ${Cop.format(d.amount)} a ${d.person}',
          failed: 'No pudimos anotarlo. La deuda sigue pendiente.',
          undo: () => repo.reopen(d.id),
          undoFailed: 'No pudimos deshacerlo. La deuda sigue como pagada.',
        );
      case _DebtAction.reopen:
        await _change(
          () => repo.reopen(d.id),
          done: 'La deuda vuelve a estar pendiente',
          failed: 'No pudimos cambiarla. Sigue como pagada.',
          undo: () => repo.markSettled(d.id),
          undoFailed: 'No pudimos deshacerlo. La deuda sigue pendiente.',
        );
      case _DebtAction.delete:
        await _change(
          () => repo.delete(d.id),
          done: 'Eliminamos la deuda',
          failed: 'No pudimos eliminarla. Sigue en tu lista.',
          undo: () => repo.restore(d.id),
          undoFailed: 'No pudimos recuperarla. Anótala de nuevo.',
        );
    }
  }

  /// Hace un cambio de una deuda y ofrece deshacerlo.
  Future<void> _change(
    Future<void> Function() action, {
    required String done,
    required String failed,
    required Future<void> Function() undo,
    required String undoFailed,
  }) async {
    final ok = await runBusy(action, failed: failed);
    if (!ok || !mounted) return;
    showUndo(
      context,
      done,
      undo: undo,
      undone: 'La deuda quedó como estaba',
      failed: undoFailed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final debts = ref.watch(personDebtsProvider);
    void add() => unawaited(context.push(Routes.newDebt));

    return switch (debts) {
      AsyncValue(:final value?) when value.isNotEmpty => AppPage.sky(
        title: 'Deudas entre personas',
        header: Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.lg),
          child: NetFigure(DebtTotals.of(value), label: 'Entre personas'),
        ),
        footer: ActionBar(
          primary: AppButton(
            label: 'Anotar una deuda',
            // Marcar o eliminar una también se ve aquí mientras tarda.
            loading: busy,
            onPressed: add,
          ),
        ),
        slivers: _sections(value),
      ),
      _ => AppPage(
        title: 'Deudas entre personas',
        children: [
          AsyncView(
            value: debts,
            what: 'tus deudas',
            onRetry: () => ref.invalidate(personDebtsProvider),
            loading: const LoadingRows('tus deudas'),
            builder: (_) => StateView(
              title: 'Que no se te olvide nadie',
              message:
                  'Anota lo que le prestaste a alguien o lo que le debes, y '
                  'márcalo cuando quede pago.',
              actionLabel: 'Anotar una deuda',
              onAction: add,
            ),
          ),
        ],
      ),
    };
  }

  List<Widget> _sections(List<PersonDebt> all) {
    final now = ref.watch(nowProvider);
    List<PersonDebt> open(DebtDirection side) => [
      for (final d in all)
        if (!d.settled && d.direction == side) d,
    ]..sort((a, b) => b.date.compareTo(a.date));
    final settled = [
      for (final d in all)
        if (d.settled) d,
    ]..sort((a, b) => b.settledOn!.compareTo(a.settledOn!));
    final sections = [
      for (final side in DebtDirection.values) (side.label, open(side)),
      ('Ya pagadas', settled),
    ].where((s) => s.$2.isNotEmpty);
    return [
      for (final (i, (title, debts)) in sections.indexed) ...[
        SliverToBoxAdapter(
          child: Section(
            title: title,
            first: i == 0,
            // Con una sola, el total es la misma cifra de la fila.
            trailing: debts.length < 2 || debts.first.settled
                ? null
                : MoneyText(debts.fold(0, (sum, d) => sum + d.amount)),
            children: const [],
          ),
        ),
        SliverList.separated(
          itemCount: debts.length,
          itemBuilder: (_, i) =>
              _DebtRow(debts[i], now: now, onTap: () => _open(debts[i])),
          separatorBuilder: (_, _) => const RowDivider(),
        ),
      ],
    ];
  }
}

class _DebtRow extends StatelessWidget {
  const _DebtRow(this.debt, {required this.now, required this.onTap});

  final PersonDebt debt;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = debt;
    final mine = d.direction == DebtDirection.theyOweMe;
    final when = d.settled
        ? '${mine ? 'Te pagó' : 'Le pagaste'} ${onDay(d.settledOn!, now)}'
        : capital(dayOf(d.date, now));
    return RowTile(
      leading: PersonAvatar(d.person),
      title: d.person,
      subtitle: [if (d.concept.isNotEmpty) d.concept, when].join('\n'),
      semanticLabel: Cop.spokenRow([
        d.person,
        '${mine ? 'Te debe' : 'Le debes'} ${Cop.spoken(d.amount)}',
        if (d.concept.isNotEmpty) d.concept,
        when,
      ]),
      value: MoneyText(
        d.amount,
        animate: false,
        color: d.settled ? context.colors.inkMuted : null,
      ),
      actions: true,
      onTap: onTap,
    );
  }
}

/// Lo que se puede hacer con una deuda.
Future<_DebtAction?> _showDebtSheet(
  BuildContext context,
  PersonDebt d,
  DateTime now,
) {
  final mine = d.direction == DebtDirection.theyOweMe;
  return showAppSheet<_DebtAction>(
    context,
    title: mine
        ? '${d.person} te ${d.settled ? 'debía' : 'debe'} '
              '${Cop.format(d.amount)}'
        : 'Le ${d.settled ? 'debías' : 'debes'} ${Cop.format(d.amount)} a '
              '${d.person}',
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetText(
          d.concept.isEmpty
              ? 'Desde ${onDay(d.date, now)}.'
              : '${d.concept}, desde ${onDay(d.date, now)}.',
        ),
        SheetButtons(
          children: [
            if (d.settled)
              AppButton.secondary(
                label: 'Todavía está pendiente',
                onPressed: () => closeWith(context, _DebtAction.reopen),
              )
            else
              AppButton(
                label: mine ? 'Ya me pagó' : 'Ya le pagué',
                onPressed: () => closeWith(context, _DebtAction.settle),
              ),
            if (mine && !d.settled)
              AppButton.secondary(
                label: 'Recordarle',
                icon: AppIcons.share,
                onPressed: () => closeWith(context, _DebtAction.remind),
              ),
            AppButton.text(
              label: 'Eliminar',
              icon: AppIcons.delete,
              color: context.colors.danger,
              expand: true,
              onPressed: () => closeWith(context, _DebtAction.delete),
            ),
          ],
        ),
      ],
    ),
  );
}
