import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/transfer_question.dart';

/// Traslados que detectamos: de a uno, con una sola pregunta. Lo que se
/// confirma deja de contar como gasto y como ingreso.
class ReviewTransfersPage extends ConsumerStatefulWidget {
  const ReviewTransfersPage({super.key});

  @override
  ConsumerState<ReviewTransfersPage> createState() =>
      _ReviewTransfersPageState();
}

class _ReviewTransfersPageState extends ConsumerState<ReviewTransfersPage>
    with BusyAction {
  /// Lo ya respondido, como estaba y como quedó: para contarlo y deshacerlo.
  final List<({Transaction before, Transaction after})> _done = [];

  /// La otra cuenta, si la persona la eligió, y de qué movimiento.
  ({String id, Account account})? _other;

  /// Qué botón se tocó, para mostrar el avance ahí.
  bool _choice = true;

  /// El siguiente acaba de aparecer: un segundo toque en el mismo sitio no
  /// puede responder por él.
  bool _settling = false;

  Account? _pickedFor(Transaction t) =>
      _other?.id == t.id ? _other!.account : null;

  Future<void> _pickOther(Transaction t) async {
    final accounts = ref.read(visibleAccountsProvider).value ?? const [];
    final picked = await pickTransferAccount(
      context,
      transaction: t,
      accounts: accounts,
      current: _pickedFor(t) ?? TransferGuess.of(t, accounts).otherThan(t),
    );
    if (picked == null || !mounted) return;
    setState(() => _other = (id: t.id, account: picked));
  }

  Future<void> _answer(Transaction t, {required bool isTransfer}) async {
    _choice = isTransfer;
    final pause = AppMotion.of(context, AppMotion.standard);
    final last = (ref.read(transfersToReviewProvider).value?.length ?? 0) <= 1;
    final accounts =
        ref.read(visibleAccountsProvider).value ?? const <Account>[];
    final after = resolveTransfer(
      t,
      isTransfer: isTransfer,
      other: _pickedFor(t) ?? TransferGuess.of(t, accounts).otherThan(t),
    );
    final ok = await runBusy(
      () => ref.read(ledgerProvider).change(t, after),
      failed: 'No pudimos guardar la respuesta. Intenta de nuevo.',
    );
    if (!ok || !mounted) return;
    last ? Haptics.success() : Haptics.commit();
    setState(() {
      _done.add((before: t, after: after));
      _settling = true;
    });
    await Future<void>.delayed(pause);
    if (mounted) setState(() => _settling = false);
  }

  Future<void> _undo() async {
    if (_done.isEmpty) return;
    final last = _done.last;
    final ok = await runBusy(
      () => ref.read(ledgerProvider).change(last.after, last.before),
      failed: 'No pudimos deshacerlo. Intenta de nuevo.',
    );
    if (!ok || !mounted) return;
    Haptics.commit();
    setState(_done.removeLast);
  }

  @override
  Widget build(BuildContext context) {
    // Las mismas que se guardan al responder: con el negocio oculto, ninguna de
    // las suyas.
    final accounts = ref.watch(visibleAccountsProvider);
    final review = ref.watch(transfersToReviewProvider);
    void retry() => retryAll(ref, [transactionsProvider, accountsProvider]);
    final both = combineAsync([accounts, review], () => review.requireValue);
    // El siguiente aparece con un fundido: con la misma pregunta en el mismo
    // sitio, sin eso no se nota que es otro.
    return StepSwitcher(
      step: both.value?.firstOrNull?.id ?? both.hasValue,
      child: switch (both) {
        AsyncValue(:final value?) when value.isNotEmpty => _Question(
          transaction: value.first,
          accounts: accounts.requireValue,
          other: _pickedFor(value.first),
          onPick: busy ? null : () => unawaited(_pickOther(value.first)),
          position: _done.length + 1,
          total: _done.length + value.length,
          saving: busy ? _choice : null,
          locked: busy || _settling,
          onUndo: _done.isEmpty ? null : () => unawaited(_undo()),
          onAnswer: ({required isTransfer}) =>
              unawaited(_answer(value.first, isTransfer: isTransfer)),
        ),
        AsyncValue(hasValue: true) => _Closing(
          done: _done,
          onUndo: _done.isEmpty || busy ? null : () => unawaited(_undo()),
        ),
        _ => AppPage.sky(
          title: 'Traslados por revisar',
          header: both.hasError ? const SizedBox.shrink() : const SkySkeleton(),
          children: [
            AsyncView(
              value: both,
              what: 'tus traslados',
              onRetry: retry,
              loading: _QuestionLoading(onRetry: retry),
              builder: (_) => const SizedBox.shrink(),
            ),
          ],
        ),
      },
    );
  }
}

class _Question extends ConsumerWidget {
  const _Question({
    required this.transaction,
    required this.accounts,
    required this.other,
    required this.onPick,
    required this.position,
    required this.total,
    required this.saving,
    required this.locked,
    required this.onUndo,
    required this.onAnswer,
  });

  final Transaction transaction;
  final List<Account> accounts;
  final Account? other;
  final VoidCallback? onPick;
  final int position;
  final int total;

  /// La respuesta que se está guardando; `null` si ninguna.
  final bool? saving;
  final bool locked;
  final VoidCallback? onUndo;
  final void Function({required bool isTransfer}) onAnswer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transaction;
    return AppPage.sky(
      title: 'Traslados por revisar',
      actions: [
        if (onUndo != null)
          CircleButton(
            icon: AppIcons.undo,
            tooltip: 'Deshacer la respuesta anterior',
            onTap: locked ? null : onUndo,
          ),
      ],
      header: Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: Semantics(
          // Al pasar al siguiente, el lector dice cuál es.
          liveRegion: true,
          child: Figure(
            key: ValueKey(t.id),
            label: '$position de $total',
            value: t.amount,
            caption: whenLabel(t.date, ref.watch(nowProvider)),
          ),
        ),
      ),
      footer: TransferAnswer(
        income: t.comesIn,
        saving: saving,
        locked: locked,
        onAnswer: onAnswer,
      ),
      children: [
        FreshnessNotice(accountSources),
        TransferQuestion(
          transaction: t,
          accounts: accounts,
          other: other,
          onPick: onPick,
        ),
      ],
    );
  }
}

/// La pregunta y las dos cuentas, mientras cargan.
class _QuestionLoading extends StatelessWidget {
  const _QuestionLoading({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: AppSpace.side.copyWith(top: AppSpace.lg, bottom: AppSpace.md),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpace.sm,
          children: [
            Skeleton(width: 280, height: 24),
            Skeleton(width: 140, height: 24),
          ],
        ),
      ),
      SkeletonRows(count: 2, onRetry: onRetry),
    ],
  );
}

/// Cierre corto: qué quedó, y la salida.
class _Closing extends StatelessWidget {
  const _Closing({required this.done, required this.onUndo});

  final List<({Transaction before, Transaction after})> done;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final moved = done
        .where((d) => d.after.isTransfer)
        .fold(0, (sum, d) => sum + d.before.amount);
    return AppPage.sky(
      title: 'Traslados por revisar',
      header: const SizedBox.shrink(),
      footer: ActionBar(
        primary: AppButton(label: 'Listo', onPressed: context.leave),
        secondary: done.isEmpty
            ? null
            : AppButton.text(
                label: 'Deshacer la última respuesta',
                expand: true,
                onPressed: onUndo,
              ),
      ),
      children: [
        // En los dos casos es una buena noticia: no queda nada pendiente.
        if (done.isEmpty)
          const StateView(
            mood: StateMood.success,
            title: 'No hay traslados por revisar',
            message:
                'Cuando veamos plata que pasa entre tus cuentas, te '
                'preguntamos aquí para que no cuente como gasto.',
          )
        else
          StateView(
            mood: StateMood.success,
            title: 'Todo en orden',
            message: moved > 0
                ? 'Los ${Cop.format(moved)} que pasaste entre tus cuentas no '
                      'cuentan como gasto.'
                : 'Siguen contando. Cámbiales la categoría cuando quieras.',
          ),
        FreshnessNotice(accountSources),
      ],
    );
  }
}
