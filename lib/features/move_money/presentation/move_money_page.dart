import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/move_money/data/money_mover.dart';
import 'package:inti/features/move_money/domain/card_amounts.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';
import 'package:inti/features/move_money/presentation/widgets/move_form.dart';
import 'package:inti/features/move_money/presentation/widgets/move_result_view.dart';
import 'package:inti/features/move_money/presentation/widgets/move_review.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/presentation/widgets/step_switcher.dart';

enum _Step { form, review, sending, result }

/// Mover plata entre tus cuentas o pagar una tarjeta, en cuatro pasos: elegir,
/// revisar, confirmar que eres tú y el resultado.
///
/// Si la plata va a una tarjeta, todo el recorrido dice "pagar".
class MoveMoneyPage extends ConsumerStatefulWidget {
  const MoveMoneyPage({super.key, this.preset});

  final MovePreset? preset;

  @override
  ConsumerState<MoveMoneyPage> createState() => _MoveMoneyPageState();
}

class _MoveMoneyPageState extends ConsumerState<MoveMoneyPage> {
  _Step _step = _Step.form;
  late String? _fromId = widget.preset?.fromId;
  late String? _toId = widget.preset?.toId;

  /// Lo escrito o lo que puso una opción; `null` si no se ha tocado.
  String? _digits;

  /// [_digits] lo puso una opción ("Pago mínimo"): la siguiente tecla empieza
  /// de nuevo en vez de pegarle cifras.
  bool _fromOption = false;
  bool _tried = false;

  /// La hoja para confirmar ya está abierta.
  bool _confirming = false;

  /// La orden que se está revisando o ya se mandó.
  MoveOrder? _order;
  late MoveResult _result;

  Account? _find(List<Account> all, String? id) =>
      all.where((a) => a.id == id).firstOrNull;

  /// La elegida o, si no, la que más plata tiene entre las que se pueden usar.
  Account? _from(List<Account> all) {
    final usable =
        all
            .where((a) => !a.isCard && a.paymentsEnabled && a.id != _toId)
            .where((a) => a.status != ConnectionStatus.needsReconnect)
            .toList()
          ..sort((a, b) => b.balance.compareTo(a.balance));
    return _find(all, _fromId) ?? usable.firstOrNull;
  }

  Account? _to(List<Account> all, Account? from) =>
      _find(all, _toId) ??
      all.where((a) => a.id != from?.id && !a.isCard).firstOrNull;

  /// Al pagar una tarjeta empieza en el pago total: es lo que más se hace.
  String _digitsFor(Account? to) {
    if (_digits != null) return _digits!;
    if (to == null || !to.isCard) return '';
    return '${cardAmounts(to).values.firstOrNull ?? ''}';
  }

  /// Lo que llega del teclado. [shown] es lo que se veía; con [replace] lo puso
  /// una opción y solo cuentan las teclas nuevas.
  void _type(String digits, String shown, {required bool replace}) =>
      setState(() {
        _digits = replace && digits.length > shown.length
            ? AmountInput.press('', digits.substring(shown.length))
            : digits;
        _fromOption = false;
        _tried = false;
      });

  void _setAmount(int amount) => setState(() {
    _digits = amount == 0 ? '' : '$amount';
    _fromOption = amount > 0;
    _tried = false;
  });

  Future<void> _pickFrom(List<Account> all, Account? from, Account? to) async {
    final id = await pickAccount(
      context,
      title: to?.isCard ?? false ? '¿Con qué pagas?' : '¿De dónde sale?',
      accounts: all.where((a) => !a.isCard).toList(),
      selected: from?.id,
    );
    if (id == null || !mounted) return;
    setState(() {
      _fromId = id;
      if (_toId == id) _toId = null;
    });
  }

  Future<void> _pickTo(List<Account> all, Account? from, Account? to) async {
    final id = await pickAccount(
      context,
      title: to?.isCard ?? false ? '¿Qué tarjeta pagas?' : '¿A dónde va?',
      accounts: all.where((a) => a.id != from?.id).toList(),
      selected: to?.id,
    );
    if (id == null || !mounted || id == to?.id) return;
    setState(() {
      _toId = id;
      // El valor de una tarjeta no es el de otra.
      final card = _find(all, id)?.isCard ?? false;
      if (card || _fromOption) _digits = null;
      _fromOption = false;
    });
  }

  void _review(Account? from, Account? to, int amount) {
    if (validateMove(from: from, to: to, amount: amount) != null) {
      setState(() => _tried = true);
      revealErrors(context);
      return;
    }
    Haptics.select();
    setState(() {
      final last = _order;
      // Las cuentas quedan fijas: el saldo cambia al mover y la de origen no
      // puede saltar a otra. La misma orden conserva su número.
      _order = last != null && last.isSame(from!, to!, amount)
          ? last
          : MoveOrder(
              from: from!,
              to: to!,
              amount: amount,
              requestId: ref.read(ledgerProvider).newId('orden'),
            );
      _fromId = from.id;
      _toId = to.id;
      _step = _Step.review;
    });
  }

  Future<void> _confirm(MoveOrder order) async {
    if (_confirming) return;
    _confirming = true;
    final amount = Cop.format(order.amount);
    final ok = await confirmIdentity(
      context,
      reason: order.paysCard
          ? 'Para pagar $amount de tu ${order.to.shortName} con '
                '${order.from.shortName}.'
          : 'Para mover $amount de ${order.from.shortName} a '
                '${order.to.shortName}.',
      pinOnly: order.amount >= highAmountThreshold,
      pinOnlyNote: 'Por ser un monto alto, escribe tu PIN de Inti.',
    );
    _confirming = false;
    if (!ok || !mounted) return;
    setState(() => _step = _Step.sending);
    final result = await _send(order);
    if (!mounted) return;
    switch (result.status) {
      case MoveStatus.done:
        Haptics.success();
      case MoveStatus.pending:
        Haptics.commit();
      case MoveStatus.rejected || MoveStatus.notSent || MoveStatus.unknown:
        Haptics.failure();
    }
    setState(() {
      _result = result;
      _step = _Step.result;
    });
  }

  /// Solo [MoveNotSent] asegura que no salió plata. Después de mandar la
  /// orden, un error (o el silencio) no dice si el banco la ejecutó.
  Future<MoveResult> _send(MoveOrder order) async {
    final now = ref.read(clockProvider);
    MoveResult failed(MoveStatus status, {String? reason}) =>
        MoveResult(status: status, reference: '', when: now(), reason: reason);
    if (!ref.read(onlineProvider)) {
      return failed(MoveStatus.notSent, reason: 'No tienes internet.');
    }
    try {
      return await ref
          .read(moneyMoverProvider)
          .move(
            from: order.from,
            to: order.to,
            amount: order.amount,
            requestId: order.requestId,
          )
          .timeout(moveTimeout);
    } on MoveNotSent {
      return failed(MoveStatus.notSent);
    } on Object {
      return failed(MoveStatus.unknown);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    if (accounts.value case final all? when all.isNotEmpty) {
      return StepSwitcher(step: _step, child: _steps(context, all));
    }
    return AppPage.sky(
      title: 'Mover plata',
      modal: true,
      header: const SizedBox.shrink(),
      children: [
        AsyncView(
          value: accounts,
          what: 'tus cuentas',
          onRetry: () => ref.invalidate(accountsProvider),
          loading: const Padding(
            padding: EdgeInsets.only(top: AppSpace.lg),
            child: SkeletonRows(count: 2),
          ),
          builder: (_) => StateView(
            title: 'Conecta un banco para mover plata',
            message:
                'Inti pasa plata entre tus cuentas con el permiso de tu '
                'banco. El efectivo no se puede mover desde aquí.',
            actionLabel: 'Conectar un banco',
            onAction: () => context.push(Routes.connectAccount),
          ),
        ),
      ],
    );
  }

  Widget _steps(BuildContext context, List<Account> all) {
    final from = _from(all);
    final to = _to(all, from);
    final digits = _digitsFor(to);
    final amount = AmountInput.value(digits);
    final paying = to?.isCard ?? false;
    final replace = _fromOption || _digits == null;
    final order = _order;
    return switch (_step) {
      _Step.form => DiscardGuard(
        // La opción que viene puesta no la escribió nadie.
        dirty: (_digits ?? '').isNotEmpty,
        title: paying ? '¿Dejar el pago?' : '¿Dejar el traslado?',
        message: 'No se ha movido plata.',
        confirmLabel: paying ? 'Dejar el pago' : 'Dejar el traslado',
        child: MoveForm(
          from: from,
          to: to,
          digits: digits,
          problem: validateMove(from: from, to: to, amount: amount),
          tried: _tried,
          now: ref.watch(nowProvider),
          onDigits: (d) => _type(d, digits, replace: replace),
          onAmount: _setAmount,
          onFrom: () => _pickFrom(all, from, to),
          onTo: () => _pickTo(all, from, to),
          onReview: () => _review(from, to, amount),
        ),
      ),
      _Step.review => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _step = _Step.form);
        },
        child: MoveReview(
          order: order!,
          onConfirm: () => unawaited(_confirm(order)),
          onEdit: () => setState(() => _step = _Step.form),
        ),
      ),
      _Step.sending => PopScope(
        canPop: false,
        child: MoveSending(order: order!),
      ),
      _Step.result => MoveResultView(
        order: order!,
        result: _result,
        onDone: () => context.pop(),
        onRetry: () => setState(() => _step = _Step.review),
        onSeeAccount: () =>
            context.pushReplacement(Routes.account(order.from.id)),
      ),
    };
  }
}
