import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart'
    show ConnectionFailure;
import 'package:inti/features/accounts/domain/institution.dart' show namesBank;
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/domain/investment_source.dart';
import 'package:inti/features/investments/presentation/investment_request.dart';
import 'package:inti/features/investments/presentation/widgets/investment_row.dart';
import 'package:inti/features/investments/presentation/widgets/source_list.dart';

enum _Step {
  pick,
  consent,
  connecting,
  done,
  failed,

  /// Se dejó de esperar: puede que sí haya quedado.
  unknown,
}

/// Conectar un banco o fondo donde hay inversiones: elegirlo, entender el
/// permiso y ver qué se trajo. Es solo para ver: Inti no compra ni vende.
class ConnectInvestmentPage extends ConsumerStatefulWidget {
  const ConnectInvestmentPage({super.key});

  @override
  ConsumerState<ConnectInvestmentPage> createState() =>
      _ConnectInvestmentPageState();
}

class _ConnectInvestmentPageState extends ConsumerState<ConnectInvestmentPage> {
  _Step _step = _Step.pick;
  InvestmentSource? _source;
  String _query = '';

  /// Empieza en la parte que se está viendo.
  late Ownership _ownership = ref.read(scopeProvider) == Scope.business
      ? Ownership.business
      : Ownership.personal;
  bool _accepted = false;
  bool _tried = false;

  final _call = BankCall();

  /// El número de esta conexión: reintentar no las duplica, ni salir y volver a
  /// pedirla.
  String? _requestId;

  /// Las que ya estaban al pedir la conexión: las nuevas del mismo banco son
  /// las que se estaban esperando. `null` si no se sabía cuáles había.
  Set<String>? _before;

  /// Por qué falló, si se sabe. Sin eso tampoco se sabe si alcanzó a quedar.
  String? _reason;
  List<Investment> _created = const [];

  @override
  void dispose() {
    _call.dispose();
    super.dispose();
  }

  RequestKey get _key =>
      ref.read(connectKeyProvider('inversiones ${_source?.id}'));

  void _choose(InvestmentSource source) => setState(() {
    _source = source;
    _requestId = _key.of(
      [
        for (final i
            in ref.read(investmentsProvider).value ?? const <Investment>[])
          if (!i.isManual && i.institution == source.name) i.id,
      ].join(' '),
    );
    _accepted = false;
    _tried = false;
    _step = _Step.consent;
  });

  void _backToList() => setState(() => _step = _Step.pick);

  /// Agregarla a mano, con lo que ya se sabe. Si se arrepiente, vuelve aquí y
  /// la búsqueda sigue puesta; al guardarla, las dos se cierran.
  Future<void> _byHand([String? place, InvestmentSource? source]) async {
    final id = await context.push<String>(
      Routes.addInvestment,
      extra: InvestmentRequest(
        place: place,
        kind: source?.kinds.first,
        ownership: _ownership,
      ),
    );
    if (id != null && mounted) context.finishTo(Routes.investment(id));
  }

  void _connect() {
    // Un segundo toque no abre otra conexión.
    if (_step == _Step.connecting) return;
    if (!_accepted) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    if (!ref.read(onlineProvider)) return _fail('No tienes internet.');
    final source = _source!;
    _before = ref.read(investmentsProvider).value?.map((i) => i.id).toSet();
    setState(() {
      _step = _Step.connecting;
      _reason = null;
    });
    unawaited(
      _call.run<List<Investment>>(
        _ask(source),
        onDone: _succeed,
        onFailed: (e) => _fail(e is ConnectionFailure ? e.message : null),
        onLimit: _giveUp,
        onAway: tellFromAway(context, source.name, key: _key),
      ),
    );
  }

  /// Si ya se habían pedido y ahora dice que son de la otra parte, vale lo
  /// último.
  Future<List<Investment>> Function() _ask(InvestmentSource source) {
    final repo = ref.read(investmentsRepositoryProvider);
    final (ownership, id, key) = (_ownership, _requestId, _key);
    final mine = ++key.asked;
    return () async {
      final made = await repo.connect(
        source,
        ownership: ownership,
        requestId: id,
      );
      if (mine != key.asked) return made;
      return [
        for (final i in made)
          if (i.ownership == ownership)
            i
          else
            await _pass(repo, i.copyWith(ownership: ownership)),
      ];
    };
  }

  static Future<Investment> _pass(
    InvestmentsRepository repo,
    Investment i,
  ) async {
    await repo.update(i);
    return i;
  }

  void _succeed(List<Investment> created) {
    // Pudo saberse antes, al volver a pedirlas.
    if (_step == _Step.done) return;
    _key.renew();
    Haptics.success();
    setState(() {
      _created = created;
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

  /// Deja de esperar. La única forma de saber cómo quedó es volver a pedir las
  /// inversiones.
  void _giveUp() {
    if (_step != _Step.connecting) return;
    _call.giveUp();
    ref.invalidate(investmentsProvider);
    setState(() => _step = _Step.unknown);
  }

  /// No se sabía si quedó y aparecieron: sí quedó.
  void _onInvestments(List<Investment> all) {
    final before = _before;
    if (_step != _Step.unknown || before == null) return;
    final found = [
      for (final i in all)
        if (!before.contains(i.id) &&
            !i.isManual &&
            i.institution == _source?.name)
          i,
    ];
    if (found.isNotEmpty) _succeed(found);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(investmentsProvider, (_, next) {
      if (next.value case final all?) _onInvestments(all);
    });
    return PopScope(
      // Desde el permiso, "atrás" vuelve a la lista. Mientras el banco
      // responde, es dejar de esperar: sale sabiendo cómo quedó.
      canPop: _step != _Step.connecting && _step != _Step.consent,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _step == _Step.consent ? _backToList() : _giveUp();
      },
      child: StepSwitcher(step: _step, child: _body()),
    );
  }

  Widget _body() {
    final source = _source;
    final name = source?.name ?? '';
    return switch (_step) {
      _Step.pick => SourceList(
        query: _query,
        onQuery: (q) => setState(() => _query = q),
        onPick: _choose,
        onByHand: _byHand,
      ),
      _Step.consent => AppPage(
        title: 'Conectar $name',
        subtitle:
            'Inti le pide permiso a $name para mostrarte tus inversiones.',
        footer: ActionBar(
          primary: AppButton(label: 'Conectar $name', onPressed: _connect),
        ),
        children: [
          const PermissionFacts(
            sees: 'Qué tienes invertido, cuánto vale y cuándo vence.',
            cannot: 'Ver tu clave, comprar, vender ni mover tu plata.',
            revoke: 'En la inversión, abajo, toca «Quitar». Cuando quieras.',
          ),
          const SizedBox(height: AppSpace.lg),
          OwnershipField(
            value: _ownership,
            onChanged: (o) => setState(() => _ownership = o),
          ),
          const SizedBox(height: AppSpace.xs),
          ConsentField(
            source: name,
            value: _accepted,
            onChanged: (v) => setState(() => _accepted = v),
            error: _tried && !_accepted
                ? 'Marca la autorización para continuar.'
                : null,
          ),
        ],
      ),
      _Step.connecting => ConnectWait(source: name, onGiveUp: _giveUp),
      _Step.done => _Done(
        source: name,
        created: _created,
        onAnother: _backToList,
      ),
      _Step.failed => ConnectOutcome(
        state: StateView(
          mood: StateMood.error,
          title: 'No pudimos conectar $name',
          message: switch (_reason) {
            final reason? => '$reason No se guardó nada.',
            null =>
              'Puede ser tu internet o una falla nuestra. Si lo intentas otra '
                  'vez, no queda repetida.',
          },
          actionLabel: 'Reintentar',
          onAction: _connect,
          secondaryLabel: 'Agregarla a mano',
          onSecondary: () => _byHand(name, source),
        ),
      ),
      _Step.unknown => ConnectUnknown(
        message:
            '$name no alcanzó a responder. Mira en Inversiones si ya está '
            'antes de conectarla otra vez.',
        checkLabel: 'Ver tus inversiones',
        // Casi siempre es la pantalla de abajo.
        onCheck: () => Navigator.of(context).canPop()
            ? context.finish()
            : context.finishTo(Routes.investments),
        onRetry: _connect,
      ),
    };
  }
}

/// Lo que se trajo, como se ve desde ahora.
class _Done extends ConsumerWidget {
  const _Done({
    required this.source,
    required this.created,
    required this.onAnother,
  });

  final String source;
  final List<Investment> created;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = created.length;
    final now = ref.watch(nowProvider);
    final byHand = (ref.watch(investmentsProvider).value ?? const [])
        .where((i) => i.isManual && namesBank(i.institution ?? '', source))
        .firstOrNull;
    return ConnectOutcome(
      state: StateView(
        mood: StateMood.success,
        title: 'Conectamos $source',
        message: n == 1
            ? 'Trajimos 1 inversión. Ya cuenta en tu patrimonio.'
            : 'Trajimos $n inversiones. Ya cuentan en tu patrimonio.',
        extra: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RowGroup(
              children: [
                for (final i in created)
                  InvestmentRow(
                    investment: i,
                    now: now,
                    showOwnership: false,
                    onTap: () => context.finishTo(Routes.investment(i.id)),
                  ),
              ],
            ),
            if (byHand != null)
              AlreadyByHand(
                title: '¿Es la misma «${byHand.name}» que llevas a mano?',
                onSee: () =>
                    unawaited(context.push(Routes.investment(byHand.id))),
              ),
          ],
        ),
        actionLabel: 'Listo',
        onAction: () => context.finish(),
        secondaryLabel: 'Conectar otro',
        onSecondary: onAnother,
      ),
    );
  }
}
