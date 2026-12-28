import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/security/confirm_identity.dart';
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

enum _Step { form, review, sending, result }

/// Aquí el efectivo no sirve: no se ofrece agregarlo.
const String _addHint = 'Un banco o una billetera';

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

  /// De dónde puede salir plata: Inti la mueve con el permiso de un banco.
  static bool _isSource(Account a) => !a.isCard && !a.isManual;

  /// La elegida o, si no, la que más plata tiene entre las que se pueden usar.
  /// Si ninguna se puede todavía, la primera: ella misma dice qué le falta.
  Account? _from(List<Account> all) {
    final sources = all.where((a) => _isSource(a) && a.id != _toId).toList()
      ..sort((a, b) => b.balance.compareTo(a.balance));
    final usable = sources.where(
      (a) => a.paymentsEnabled && a.status != ConnectionStatus.needsReconnect,
    );
    return _find(all, _fromId) ?? usable.firstOrNull ?? sources.firstOrNull;
  }

  Account? _to(List<Account> all, Account? from) =>
      _find(all, _toId) ??
      all.where((a) => a.id != from?.id && _isSource(a)).firstOrNull;

  /// Por qué no salen las que se llevan a mano, si hay alguna. A Efectivo se
  /// llega por el cajero: [toCash] cuenta cómo queda anotado.
  static String? _whyNotManual(List<Account> all, {bool toCash = false}) {
    final manual = all.where((a) => a.isManual).toList();
    if (manual.isEmpty) return null;
    final cash = manual.where((a) => a.kind == AccountKind.cash).firstOrNull;
    final who = manual.length == 1
        ? '${manual.single.shortName} no sale aquí porque se lleva a mano'
        : 'Las que llevas a mano no salen aquí';
    final why = '$who: Inti solo mueve plata entre cuentas conectadas.';
    if (!toCash || cash == null) return why;
    return '$why Si sacas del cajero, el retiro llega solo a Movimientos y ahí '
        'dices que fue un traslado a ${cash.shortName}.';
  }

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
      accounts: all.where(_isSource).toList(),
      selected: from?.id,
      reconnects: true,
      note: _whyNotManual(all),
      addHint: _addHint,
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
      accounts: all.where((a) => a.id != from?.id && !a.isManual).toList(),
      selected: to?.id,
      note: _whyNotManual(all, toCash: true),
      addHint: _addHint,
    );
    if (id == null || !mounted || id == to?.id) return;
    setState(() {
      _toId = id;
      // Lo que escribió la persona se queda. Lo que puso una opción, o nada, da
      // paso a lo que proponga esta: el valor de una tarjeta no es el de otra.
      if (_fromOption || (_digits ?? '').isEmpty) _digits = null;
      _fromOption = false;
    });
  }

  void _review(Account? from, Account? to, int amount) {
    if (!ref.read(visibleAccountsProvider).hasValue) {
      showToast(
        context,
        'Tus cuentas aún no cargan. Espera un momento.',
        kind: ToastKind.failed,
      );
      return;
    }
    if (validateMove(from: from, to: to, amount: amount) != null) {
      setState(() => _tried = true);
      revealErrors(context);
      return;
    }
    Haptics.select();
    setState(() {
      // Las cuentas quedan fijas: el saldo cambia al mover y la de origen no
      // puede saltar a otra. La misma orden conserva su número.
      final same = [
        ?_order,
        ...ref.read(unansweredOrdersProvider),
      ].where((o) => o.isSame(from!, to!, amount) && !o.wentOut(from));
      _order = MoveOrder(
        from: from!,
        to: to!,
        amount: amount,
        requestId:
            same.firstOrNull?.requestId ??
            ref.read(ledgerProvider).newId('orden'),
      );
      _fromId = from.id;
      _toId = to.id;
      _step = _Step.review;
    });
  }

  /// Lo mismo, dejando en la cuenta con qué pagar el 4x1000.
  void _leaveGmf(MoveOrder order) {
    final amount = allButGmf(order.from.balance);
    _setAmount(amount);
    _review(order.from, order.to, amount);
  }

  Future<void> _confirm(MoveOrder order) async {
    if (_confirming) return;
    // Sin internet no hay a quién mandarla: no se pide el PIN para nada.
    if (!ref.read(onlineProvider)) {
      showToast(
        context,
        'Sigues sin internet. No se ha movido plata.',
        kind: ToastKind.failed,
      );
      return;
    }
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
    final unanswered = ref.read(unansweredOrdersProvider);
    final result = await _send(order);
    unanswered.removeWhere((o) => o.requestId == order.requestId);
    if (result.status == MoveStatus.unknown) unanswered.add(order);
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
    // Con el negocio oculto, sus cuentas no se ofrecen: la plata iría a una que
    // ya no se ve.
    final accounts = ref.watch(visibleAccountsProvider);
    final all = accounts.value;
    // Ya hay una orden: la pantalla no cambia aunque la cuenta deje de estar.
    final started = _step != _Step.form;
    if (accounts.failed || (all != null && !all.any(_isSource) && !started)) {
      return AppPage.sky(
        title: 'Mover plata',
        modal: true,
        header: const SizedBox.shrink(),
        children: [
          AsyncView(
            value: accounts,
            what: 'tus cuentas',
            onRetry: () => ref.invalidate(accountsProvider),
            builder: (_) => StateView(
              title: 'Conecta un banco para mover plata',
              message:
                  'Inti pasa plata entre tus cuentas con el permiso de tu '
                  'banco. El efectivo no se puede mover desde aquí.',
              actionLabel: 'Conectar un banco',
              onAction: () => requestAccount(context),
            ),
          ),
        ],
      );
    }
    return StepSwitcher(step: _step, child: _steps(context, all));
  }

  /// Los pasos. [accounts] es `null` mientras cargan: el formulario ya se ve y
  /// el monto se puede ir escribiendo.
  Widget _steps(BuildContext context, List<Account>? accounts) {
    final all = accounts ?? const <Account>[];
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
          loading: accounts == null,
          online: ref.watch(onlineProvider),
          now: ref.watch(nowProvider),
          onDigits: (d) => _type(d, digits, replace: replace),
          onAmount: _setAmount,
          onFrom: () => _pickFrom(all, from, to),
          onTo: () => _pickTo(all, from, to),
          onReview: () => _review(from, to, amount),
          onReload: () => ref.invalidate(accountsProvider),
        ),
      ),
      _Step.review => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          // Mientras se desvanece, con la orden ya mandada, no devuelve nada.
          if (!didPop && _step == _Step.review) {
            setState(() => _step = _Step.form);
          }
        },
        child: MoveReview(
          order: order!,
          online: ref.watch(onlineProvider),
          onConfirm: () => unawaited(_confirm(order)),
          onEdit: () => setState(() => _step = _Step.form),
          onLeaveGmf: () => _leaveGmf(order),
        ),
      ),
      // Ni "atrás" ni algo que llegue de afuera (un aviso, el widget) la quita:
      // la persona tiene que saber cómo quedó.
      _Step.sending => DiscardGuard(
        dirty: false,
        busy: true,
        title: '',
        confirmLabel: '',
        child: MoveSending(order: order!),
      ),
      _Step.result => MoveResultView(
        order: order!,
        result: _result,
        onDone: () => context.finish(),
        onRetry: () => setState(() => _step = _Step.review),
        onSeeAccount: () => context.finishTo(Routes.account(order.from.id)),
      ),
    };
  }
}
