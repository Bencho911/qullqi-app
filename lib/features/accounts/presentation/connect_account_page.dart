import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';
import 'package:inti/features/accounts/presentation/account_request.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/widgets/connect_account_steps.dart';
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';
import 'package:inti/features/accounts/presentation/widgets/institution_list.dart';

enum _Step {
  /// Buscar y elegir el banco.
  pick,

  /// De quién es la plata y qué se autoriza.
  consent,
  connecting,
  done,
  failed,

  /// Se dejó de esperar: puede que sí haya quedado.
  unknown,
}

/// Conectar un banco: elegirlo, entender el permiso y ver el resultado.
///
/// Con [reconnectAccountId] renueva un permiso vencido y es más corto: no
/// vuelve a preguntar lo que ya se sabe.
///
/// Si la abrió un formulario que necesita una cuenta ([AccountRequest]), al
/// terminar vuelve a él con la cuenta.
class ConnectAccountPage extends ConsumerStatefulWidget {
  const ConnectAccountPage({super.key, this.reconnectAccountId});

  final String? reconnectAccountId;

  @override
  ConsumerState<ConnectAccountPage> createState() => _ConnectAccountPageState();
}

class _ConnectAccountPageState extends ConsumerState<ConnectAccountPage> {
  late final AccountRequest? _request = AccountRequest.of(context);

  /// La cuenta cuyo permiso se renueva: la que pidió quien abrió la pantalla o
  /// la que se tocó en la lista.
  late String? _reconnectId = widget.reconnectAccountId;
  late _Step _step = _reconnectId == null ? _Step.pick : _Step.consent;

  Institution? _bank;
  String _query = '';

  /// Empieza en la parte que se está viendo: quien conecta desde Negocio
  /// espera ver la cuenta ahí.
  late Ownership _ownership = ref.read(scopeProvider) == Scope.business
      ? Ownership.business
      : Ownership.personal;
  bool _payments = false;
  bool _accepted = false;
  bool _tried = false;

  final _call = BankCall();

  /// El número de esta conexión: reintentar no la duplica, ni salir y volver a
  /// pedirla.
  String? _requestId;

  /// Las que ya estaban al pedir la conexión: una nueva del mismo banco es la
  /// que se estaba esperando. `null` si no se sabía cuáles había: ahí ninguna
  /// se puede dar por nueva.
  Set<String>? _before;

  /// Por qué falló, si se sabe. Sin eso tampoco se sabe si alcanzó a quedar.
  String? _reason;
  String? _connectedId;

  bool get _fromList => widget.reconnectAccountId == null;

  @override
  void dispose() {
    _call.dispose();
    super.dispose();
  }

  Account? _find(String? id) =>
      ref.watch(accountsProvider).value?.where((a) => a.id == id).firstOrNull;

  RequestKey get _key => ref.read(connectKeyProvider('cuenta ${_bank?.id}'));

  void _choose(Institution bank) => setState(() {
    _bank = bank;
    _requestId = _key.of(
      [
        for (final a in ref.read(accountsProvider).value ?? const <Account>[])
          if (!a.isManual && a.institution == bank.name) a.id,
      ].join(' '),
    );
    _payments = false;
    _accepted = false;
    _tried = false;
    _step = _Step.consent;
  });

  void _renew(Account account) => setState(() {
    _reconnectId = account.id;
    _step = _Step.consent;
  });

  void _backToList() => setState(() {
    _reconnectId = null;
    _step = _Step.pick;
  });

  /// Agregarla a mano, con lo que ya se sabe de ella. Si se arrepiente, vuelve
  /// aquí y la búsqueda sigue puesta.
  Future<void> _byHand({Institution? bank, String? name}) async {
    final id = await context.push<String>(
      Routes.manualAccount,
      extra: AccountRequest(
        name: name,
        kind: bank?.kind ?? (name == null ? null : AccountKind.savings),
        ownership: _ownership,
        quiet: _request != null,
      ),
    );
    if (id == null || !mounted) return;
    _request == null
        ? context.finishTo(Routes.account(id))
        : context.finish(id);
  }

  void _connect(String name) {
    // Un segundo toque no abre otra conexión.
    if (_step == _Step.connecting) return;
    final reconnect = _reconnectId;
    if (reconnect == null && !_accepted) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    if (!ref.read(onlineProvider)) return _fail('No tienes internet.');
    _before = ref.read(accountsProvider).value?.map((a) => a.id).toSet();
    setState(() {
      _step = _Step.connecting;
      _reason = null;
    });
    final repo = ref.read(accountsRepositoryProvider);
    unawaited(
      _call.run<String>(
        reconnect == null
            ? _ask(repo)
            : () async {
                await repo.reconnect(reconnect);
                return reconnect;
              },
        onDone: _succeed,
        onFailed: (e) => _fail(e is ConnectionFailure ? e.message : null),
        onLimit: _giveUp,
        onAway: tellFromAway(
          context,
          name,
          key: reconnect == null ? _key : null,
        ),
      ),
    );
  }

  /// La conexión nueva, con lo que se respondió hasta ahora: mientras el banco
  /// contesta se puede elegir otro.
  Future<String> Function() _ask(AccountsRepository repo) {
    final (bank, id) = (_bank!, _requestId);
    final (ownership, payments, key) = (_ownership, _payments, _key);
    final mine = ++key.asked;
    return () async {
      final account = await repo.connect(
        bank,
        payments: payments,
        ownership: ownership,
        requestId: id,
      );
      // Si ya la había pedido con otras respuestas, valen las últimas, aunque
      // ya no esté mirando.
      if (mine != key.asked) return account.id;
      if (account.ownership != ownership) {
        await repo.setOwnership(account.id, ownership);
      }
      if (account.paymentsEnabled && !payments) {
        await repo.setPaymentsEnabled(account.id, enabled: false);
      }
      return account.id;
    };
  }

  void _succeed(String id) {
    // Pudo saberse antes, al volver a pedir las cuentas.
    if (_step == _Step.done) return;
    _key.renew();
    Haptics.success();
    setState(() {
      _connectedId = id;
      _step = _Step.done;
    });
  }

  void _fail(String? reason) {
    Haptics.failure();
    setState(() {
      _reason = reason;
      _step = _Step.failed;
    });
  }

  /// Deja de esperar: se acabó el tiempo, lo pidió la persona o tocó "atrás".
  /// La única forma de saber cómo quedó es volver a pedir las cuentas.
  void _giveUp() {
    if (_step != _Step.connecting) return;
    _call.giveUp();
    ref.invalidate(accountsProvider);
    setState(() => _step = _Step.unknown);
  }

  /// No se sabía si quedó y la cuenta apareció: sí quedó.
  void _onAccounts(List<Account> all) {
    if (_step != _Step.unknown) return;
    final id = _reconnectId;
    final before = _before;
    final found = all.where(
      (a) => id != null
          ? a.id == id && a.status == ConnectionStatus.connected
          : before != null &&
                !before.contains(a.id) &&
                !a.isManual &&
                a.institution == _bank?.name,
    );
    if (found.isNotEmpty) _succeed(found.first.id);
  }

  void _onBack() => switch (_step) {
    _Step.connecting => _giveUp(),
    _Step.consent => _backToList(),
    _Step.done => context.finish(_connectedId),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final waiting = _request != null;
    ref.listen(accountsProvider, (_, next) {
      if (next.value case final all?) _onAccounts(all);
    });
    return PopScope(
      canPop: switch (_step) {
        // Salir sin más dejaría a la persona sin saber cómo quedó.
        _Step.connecting => false,
        // "Atrás" vuelve a la lista de bancos.
        _Step.consent => !_fromList,
        // La cuenta ya existe: cerrar también la entrega.
        _Step.done => !waiting,
        _ => true,
      },
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: StepSwitcher(
        step: _step,
        child: _reconnectId == null ? _connectNew() : _reconnect(),
      ),
    );
  }

  Widget _connectNew() {
    final bank = _bank;
    return switch (_step) {
      _Step.pick => InstitutionList(
        query: _query,
        onQuery: (q) => setState(() => _query = q),
        onPick: _choose,
        onReconnect: _renew,
        onByHand: _byHand,
      ),
      _Step.consent => AccountConsent(
        bank: bank!,
        ownership: _ownership,
        onOwnership: (o) => setState(() => _ownership = o),
        payments: _payments,
        onPayments: (v) => setState(() => _payments = v),
        accepted: _accepted,
        onAccepted: (v) => setState(() => _accepted = v),
        tried: _tried,
        onConnect: () => _connect(bank.name),
      ),
      _Step.connecting => ConnectWait(source: bank!.name, onGiveUp: _giveUp),
      _Step.done => AccountConnected(
        account: _find(_connectedId),
        title: 'Conectamos ${bank!.name}',
        message: 'Su saldo ya cuenta en tu patrimonio.',
        onAnother: _backToList,
        onUse: _use,
      ),
      _Step.failed => ConnectOutcome(
        state: StateView(
          mood: StateMood.error,
          title: 'No pudimos conectar ${bank!.name}',
          message: switch (_reason) {
            final reason? => '$reason No se guardó nada.',
            null =>
              'Puede ser tu internet o una falla nuestra. Si lo intentas otra '
                  'vez, no queda repetida.',
          },
          actionLabel: 'Reintentar',
          onAction: () => _connect(bank.name),
          secondaryLabel: 'Agregarla a mano',
          onSecondary: () => _byHand(bank: bank, name: bank.name),
        ),
      ),
      _Step.unknown => _unknown(
        bank!.name,
        check: 'Mira en Cuentas si ya está antes de conectarla otra vez.',
        checkInForm: 'Si quedó, la verás al elegir la cuenta.',
      ),
    };
  }

  /// Volver con la cuenta al formulario que la espera; `null` si no hay uno.
  VoidCallback? get _use =>
      _request == null ? null : () => context.finish(_connectedId);

  /// A dónde ir a mirar cómo quedó. Con un formulario a medias debajo no se va
  /// a Cuentas: se perdería.
  String get _checkLabel =>
      _request == null ? 'Ver tus cuentas' : 'Volver a lo que hacías';

  void _check() =>
      _request == null ? context.go(Routes.accounts) : context.finish();

  Widget _unknown(
    String name, {
    required String check,
    required String checkInForm,
  }) {
    final waiting = _request != null;
    return ConnectUnknown(
      message: '$name no alcanzó a responder. ${waiting ? checkInForm : check}',
      checkLabel: _checkLabel,
      onCheck: _check,
      onRetry: () => _connect(name),
      retryFirst: waiting,
    );
  }

  Widget _reconnect() {
    final accounts = ref.watch(accountsProvider);
    final account = _find(_reconnectId);
    if (account == null) {
      if (!accounts.hasValue && !accounts.failed) {
        return AppPage(
          title: 'Reconectar',
          modal: true,
          children: [
            LoadingRows(
              what: 'esta cuenta',
              count: 2,
              onRetry: () => ref.invalidate(accountsProvider),
            ),
          ],
        );
      }
      return AppPage.sky(
        title: 'Reconectar',
        modal: true,
        header: const SizedBox.shrink(),
        children: [
          AsyncView(
            value: accounts,
            what: 'esta cuenta',
            onRetry: () => ref.invalidate(accountsProvider),
            builder: (_) => StateView(
              mood: StateMood.nothing,
              title: 'Esta cuenta ya no está en Inti',
              message: 'Puede que la hayas quitado.',
              actionLabel: _checkLabel,
              onAction: _check,
            ),
          ),
        ],
      );
    }
    final name = account.institution;
    final seen = account.isCard ? 'lo que debes' : 'el saldo';
    return switch (_step) {
      _Step.connecting => ConnectWait(source: name, onGiveUp: _giveUp),
      _Step.done => AccountConnected(
        account: account,
        title: 'Reconectamos $name',
        message: 'Ya ves $seen de hoy.',
        onUse: _use,
      ),
      _Step.failed => ConnectOutcome(
        state: StateView(
          mood: StateMood.error,
          title: 'No pudimos reconectar $name',
          message:
              '${_reason ?? 'Puede ser tu internet o una falla nuestra.'} '
              'Sigues viendo $seen '
              '${dataAge(account.lastSync, ref.watch(nowProvider))}.',
          actionLabel: 'Reintentar',
          onAction: () => _connect(name),
          secondaryLabel: 'Ahora no',
          onSecondary: () => context.finish(),
        ),
      ),
      _Step.unknown => _unknown(
        name,
        check: 'En Cuentas se ve si el permiso sigue vencido.',
        checkInForm: 'Al elegir la cuenta se ve si el permiso sigue vencido.',
      ),
      // Llegó por un aviso viejo: ya no hay nada que reconectar.
      _ when account.status != ConnectionStatus.needsReconnect =>
        AccountConnected(
          account: account,
          title: '$name ya está conectada',
          message: 'No tienes que hacer nada.',
          onUse: _request == null ? null : () => context.finish(account.id),
        ),
      _ => ReconnectAccount(account: account, onConnect: () => _connect(name)),
    };
  }
}
