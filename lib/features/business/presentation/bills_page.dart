import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/presentation/widgets/ask_account.dart';
import 'package:inti/features/business/presentation/widgets/due_landscape.dart';
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/home/presentation/widgets/payment_row.dart'
    show urgentDays;
import 'package:inti/features/transactions/domain/transaction.dart';

/// Lo que se puede hacer con un pago desde su hoja.
enum _BillAction { pay, stillOwed, delete }

/// Pagos a proveedores: cuánto debe el negocio y qué se venció.
class BillsPage extends ConsumerStatefulWidget {
  const BillsPage({super.key});

  @override
  ConsumerState<BillsPage> createState() => _BillsPageState();
}

class _BillsPageState extends ConsumerState<BillsPage> with BusyAction {
  /// Lo que se está haciendo con cada uno: lo dice su fila, que mientras tanto
  /// no se toca.
  final Map<String, String> _doing = {};

  /// Hace [action] con [b] y dice cómo salió. `false` si no se pudo.
  Future<bool> _with(
    Bill b,
    String doing,
    Future<void> Function() action, {
    required String failed,
  }) async {
    if (_doing.containsKey(b.id)) return false;
    setState(() => _doing[b.id] = doing);
    final ok = await runBusy(action, failed: failed, inTurn: true);
    _doing.remove(b.id);
    if (mounted) setState(() {});
    return ok;
  }

  void _create() => unawaited(context.push(Routes.newBill));

  Future<void> _open(Bill b, DateTime now) async {
    final action = await showAppSheet<_BillAction>(
      context,
      title: b.supplier,
      builder: (_) => _BillSheet(b, now: now),
    );
    if (!mounted) return;
    switch (action) {
      case _BillAction.pay:
        await _pay(b);
      case _BillAction.stillOwed:
        await _stillOwed(b);
      case _BillAction.delete:
        await _delete(b);
      case null:
        break;
    }
  }

  Future<void> _pay(Bill b) async {
    final account = await askAccount(
      context,
      ref,
      title: '¿De qué cuenta salió la plata?',
    );
    if (account == null || !mounted) return;
    final ledger = ref.read(businessLedgerProvider);
    // Cómo quedó se dice aunque ya no esté en esta pantalla.
    final lasting = lastingContext(context);
    final ok = await _with(
      b,
      'Registrando el pago…',
      () => ledger.pay(b.id, accountId: account.id),
      failed: 'No pudimos registrar el pago. Sigue pendiente.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'Salieron ${Cop.format(b.amount)} de ${account.shortName}',
      undo: () => ledger.undoPay(b.id),
      undone: 'El pago a ${b.supplier} sigue pendiente',
      failed: 'No pudimos deshacerlo. El pago sigue registrado.',
    );
  }

  /// Se marcó por error, o el pago se devolvió.
  Future<void> _stillOwed(Bill b) async {
    final ledger = ref.read(businessLedgerProvider);
    final lasting = lastingContext(context);
    late final Reopened reopened;
    final ok = await _with(
      b,
      'Dejándolo pendiente…',
      () async => reopened = await ledger.stillOwedTo(b),
      failed: 'No pudimos cambiarlo. El pago sigue registrado.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'El pago a ${b.supplier} vuelve a quedar pendiente',
      undo: reopened.undo,
      undone: 'El pago a ${b.supplier} quedó registrado otra vez',
      failed: 'No pudimos deshacerlo. El pago sigue pendiente.',
    );
  }

  Future<void> _delete(Bill b) async {
    final ledger = ref.read(businessLedgerProvider);
    final lasting = lastingContext(context);
    final what = 'el pago a ${b.supplier}';
    late final Bill gone;
    final ok = await _with(
      b,
      'Eliminando…',
      () async => gone = await ledger.removeBill(b),
      failed: 'No pudimos eliminar $what. Sigue en tu lista.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'Eliminamos $what',
      undo: () => ledger.restoreBill(gone),
      undone: 'Devolvimos $what a tu lista',
      failed: 'No pudimos devolver $what. Intenta de nuevo.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final bills = ref.watch(billsProvider);
    final now = ref.watch(nowProvider);
    // Se cargan desde ya: al tocar "Ya le pagué" la lista abre de una.
    ref.watch(accountsProvider);
    final all = bills.value ?? const <Bill>[];
    void retry() => ref.invalidate(billsProvider);

    List<Bill> of(BillStatus s) =>
        all.where((b) => b.statusAt(now) == s).toList()
          ..sort((a, b) => a.due.compareTo(b.due));
    final groups = [
      ('Vencidos', of(BillStatus.overdue)),
      ('Por vencer', of(BillStatus.pending)),
      (
        'Pagados',
        of(BillStatus.paid)..sort((a, b) => b.paidOn!.compareTo(a.paidOn!)),
      ),
    ].where((g) => g.$2.isNotEmpty).toList();

    return AppPage.sky(
      title: 'Pagos a proveedores',
      header: switch (bills) {
        AsyncValue(:final value?) when value.isNotEmpty => _Owing(value, now),
        AsyncValue(hasValue: false, hasError: false) => dueSkeleton,
        _ => const SizedBox.shrink(),
      },
      footer: all.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Registrar pago pendiente',
                icon: AppIcons.add,
                onPressed: _create,
              ),
            ),
      slivers: [
        for (final (n, (title, items)) in groups.indexed)
          SliverGroup(
            title: title,
            count: items.length,
            first: n == 0,
            builder: (i) => _BillRow(
              items[i],
              now: now,
              doing: _doing[items[i].id],
              onTap: () => _open(items[i], now),
            ),
          ),
      ],
      children: [
        AsyncView(
          value: bills,
          what: 'tus pagos a proveedores',
          onRetry: retry,
          loading: LoadingRows(onRetry: retry),
          builder: (value) => value.isEmpty
              ? StateView(
                  title: 'Anota lo que debes',
                  message:
                      'Registra lo que le debes a tus proveedores. Lo restamos '
                      'de tu disponible y te avisamos antes de que venza.',
                  actionLabel: 'Registrar pago pendiente',
                  onAction: _create,
                )
              : const SizedBox.shrink(),
        ),
        FreshnessNotice([billsProvider]),
      ],
    );
  }
}

/// Lo que debes, y cuándo toca pagarlo.
class _Owing extends StatelessWidget {
  const _Owing(this.all, this.now);

  final List<Bill> all;
  final DateTime now;

  String _caption(List<Bill> open) {
    if (open.isEmpty) return 'Estás al día con tus proveedores.';
    final n = open.length;
    final late = open
        .where((b) => b.statusAt(now) == BillStatus.overdue)
        .length;
    if (late == 0) {
      return nextDue(
        open.reduce((a, b) => a.due.isBefore(b.due) ? a : b).due,
        now: now,
        count: n,
        one: 'Es un pago',
        first: 'El primero',
      );
    }
    if (n == 1) return 'Es un pago y ya se venció.';
    if (late == n) return 'Los $n pagos ya se vencieron.';
    return late == 1
        ? '1 de $n pagos ya se venció.'
        : '$late de $n pagos ya se vencieron.';
  }

  @override
  Widget build(BuildContext context) {
    final open = all.where((b) => b.paidOn == null).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Figure(
          label: 'Debes a proveedores',
          value: open.fold(0, (s, b) => s + b.amount),
          caption: _caption(open),
        ),
        if (open.isEmpty)
          const SizedBox(height: AppSpace.lg)
        else
          DueLandscape(
            now: now,
            items: [
              for (final b in open)
                (name: b.supplier, amount: b.amount, due: b.due),
            ],
          ),
      ],
    );
  }
}

class _BillRow extends StatelessWidget {
  const _BillRow(
    this.bill, {
    required this.now,
    required this.doing,
    required this.onTap,
  });

  final Bill bill;
  final DateTime now;

  /// Lo que se está haciendo con él ("Eliminando…"), o `null`.
  final String? doing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = bill;
    final paid = b.paidOn != null;
    final idle = doing == null;
    final when =
        doing ??
        (paid
            ? 'Pagado el ${Dates.day(b.paidOn!, now)}'
            : Dates.dueLabel(b.due, now));
    return RowTile(
      onTap: idle ? onTap : null,
      actions: idle,
      semanticLabel: Cop.spokenRow([
        b.supplier,
        b.concept,
        when,
        Cop.spoken(b.amount),
      ]),
      leading: paid
          ? const LeadingIcon(AppIcons.check)
          : DueDay(b.due, now: now, soonDays: urgentDays),
      // Igual que en "Lo que viene": la misma deuda se llama igual.
      title: '${b.supplier}: ${b.concept}',
      titleMaxLines: 4,
      subtitle: when,
      subtitleColor: b.statusAt(now) == BillStatus.overdue && idle
          ? c.danger
          : null,
      value: RowAmount(b.amount, muted: paid),
    );
  }
}

/// Un pago de cerca: qué es, cuándo vence y qué hacer con él.
class _BillSheet extends StatelessWidget {
  const _BillSheet(this.bill, {required this.now});

  final Bill bill;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = bill;
    final paid = b.paidOn != null;
    void choose(_BillAction a) => Navigator.of(context).pop(a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactList(
          children: [
            FactRow('Qué es', b.concept),
            FactRow.money('Valor', b.amount),
            if (b.boughtOn case final day?)
              FactRow('Le compraste el', Dates.day(day, now)),
            FactRow(
              paid ? 'Pagado el' : Dates.dueLabel(b.due, now),
              Dates.day(b.paidOn ?? b.due, now),
              valueColor: b.statusAt(now) == BillStatus.overdue
                  ? c.danger
                  : null,
            ),
            FactRow('Categoría', Categories.byId(b.categoryId).name),
          ],
        ),
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.xs,
            children: [
              if (!paid)
                AppButton(
                  label: 'Ya le pagué',
                  onPressed: () => choose(_BillAction.pay),
                )
              else
                AppButton.secondary(
                  label: 'Todavía no le he pagado',
                  onPressed: () => choose(_BillAction.stillOwed),
                ),
              AppButton.text(
                label: paid ? 'Eliminar este registro' : 'Eliminar este pago',
                color: c.danger,
                expand: true,
                onPressed: () => choose(_BillAction.delete),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
