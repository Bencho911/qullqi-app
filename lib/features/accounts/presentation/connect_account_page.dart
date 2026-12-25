import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/manual_account_page.dart';
import 'package:inti/features/accounts/presentation/widgets/account_row.dart';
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

  /// El banco no se pudo conectar: se agrega a mano con lo que ya se sabe.
  manual,
}

/// Conectar un banco: elegirlo, entender el permiso y ver el resultado.
///
/// Con [reconnectAccountId] renueva un permiso vencido y es más corto: no
/// vuelve a preguntar lo que ya se sabe.
class ConnectAccountPage extends ConsumerStatefulWidget {
  const ConnectAccountPage({super.key, this.reconnectAccountId});

  final String? reconnectAccountId;

  @override
  ConsumerState<ConnectAccountPage> createState() => _ConnectAccountPageState();
}

class _ConnectAccountPageState extends ConsumerState<ConnectAccountPage> {
  late _Step _step = _reconnecting ? _Step.consent : _Step.pick;

  /// Banco elegido. Si no está en la lista, solo se sabe su nombre
  /// ([_manualName]).
  Institution? _bank;
  String? _manualName;
  String _query = '';

  /// Empieza en la parte que se está viendo: quien conecta desde Negocio
  /// espera ver la cuenta ahí.
  late Ownership _ownership = ref.read(scopeProvider) == Scope.business
      ? Ownership.business
      : Ownership.personal;
  bool _payments = false;
  bool _accepted = false;
  bool _tried = false;

  /// Lo que dijo el banco al fallar; `null` si no fue el banco.
  String? _bankError;
  String? _connectedId;

  bool get _reconnecting => widget.reconnectAccountId != null;

  Account? _find(String? id) =>
      ref.watch(accountsProvider).value?.where((a) => a.id == id).firstOrNull;

  void _choose(Institution bank) => setState(() {
    _bank = bank;
    _payments = false;
    _accepted = false;
    _tried = false;
    _step = _Step.consent;
  });

  void _byHand({String? name}) => setState(() {
    _manualName = name;
    _step = _Step.manual;
  });

  void _backToList() => setState(() => _step = _Step.pick);

  Future<void> _connect(String name) async {
    // Un segundo toque no abre otra conexión.
    if (_step == _Step.connecting) return;
    if (!_reconnecting && !_accepted) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    setState(() {
      _step = _Step.connecting;
      _bankError = null;
    });
    final repo = ref.read(accountsRepositoryProvider);
    try {
      if (_reconnecting) {
        await repo.reconnect(widget.reconnectAccountId!);
        _connectedId = widget.reconnectAccountId;
      } else {
        final account = await repo.connect(
          _bank!,
          payments: _payments,
          ownership: _ownership,
        );
        _connectedId = account.id;
      }
      _finish(_Step.done, 'Listo. Conectamos $name');
    } on ConnectionFailure catch (e) {
      _bankError = e.message;
      _finish(_Step.failed, 'No pudimos conectar $name');
    } on Object {
      _finish(_Step.failed, 'No pudimos conectar $name');
    }
  }

  void _finish(_Step step, String spoken) {
    if (!mounted) return;
    step == _Step.done ? Haptics.success() : Haptics.failure();
    setState(() => _step = step);
    announceStep(context, spoken);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Mientras el banco responde no se sale; desde el permiso, "atrás"
      // vuelve a la lista.
      canPop:
          _step != _Step.connecting &&
          (_reconnecting || _step != _Step.consent),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step == _Step.consent) _backToList();
      },
      child: KeyedSubtree(
        key: ValueKey(_step),
        child: _reconnecting ? _reconnect() : _connectNew(),
      ),
    );
  }

  Widget _connectNew() {
    final bank = _bank;
    return switch (_step) {
      _Step.consent => _Consent(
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
      _Step.connecting => ConnectWait(source: bank!.name),
      _Step.done => _Done(
        account: _find(_connectedId),
        title: 'Conectamos ${bank!.name}',
        message: 'Su saldo ya cuenta en tu patrimonio.',
        onAnother: _backToList,
      ),
      _Step.failed => ConnectOutcome(
        state: StateView(
          mood: StateMood.error,
          title: 'No pudimos conectar ${bank!.name}',
          message:
              '${_bankError ?? 'Puede ser tu internet o una falla nuestra.'} '
              'No se guardó nada.',
          actionLabel: 'Reintentar',
          onAction: () => _connect(bank.name),
          secondaryLabel: 'Agregarla a mano',
          onSecondary: () => _byHand(name: bank.name),
        ),
      ),
      _Step.manual => ManualAccountPage(
        name: _manualName,
        kind: bank?.name == _manualName ? bank?.kind : AccountKind.savings,
        ownership: _ownership,
      ),
      _Step.pick => InstitutionList(
        query: _query,
        onQuery: (q) => setState(() => _query = q),
        onPick: _choose,
        onByHand: ({bank, name}) {
          _bank = bank;
          _byHand(name: name);
        },
      ),
    };
  }

  Widget _reconnect() {
    final accounts = ref.watch(accountsProvider);
    final account = _find(widget.reconnectAccountId);
    if (account == null) {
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
              message: 'Puede que la hayas desconectado.',
              actionLabel: 'Ver tus cuentas',
              onAction: () => context.go(Routes.accounts),
            ),
          ),
        ],
      );
    }
    final name = account.institution;
    return switch (_step) {
      _Step.connecting => ConnectWait(source: name),
      _Step.done => _Done(
        account: account,
        title: 'Reconectamos $name',
        message:
            'Ya ves ${account.isCard ? 'lo que debes' : 'el saldo de hoy'}.',
      ),
      _Step.failed => ConnectOutcome(
        state: StateView(
          mood: StateMood.error,
          title: 'No pudimos reconectar $name',
          message:
              '${_bankError ?? 'Puede ser tu internet o una falla nuestra.'} '
              'Sigues viendo el dato '
              '${dataAge(account.lastSync, ref.watch(nowProvider))}.',
          actionLabel: 'Reintentar',
          onAction: () => _connect(name),
          secondaryLabel: 'Ahora no',
          onSecondary: () => context.pop(),
        ),
      ),
      // Llegó por un aviso viejo: ya no hay nada que reconectar.
      _ when account.status != ConnectionStatus.needsReconnect => _Done(
        account: account,
        title: '$name ya está conectada',
        message: 'No tienes que hacer nada.',
      ),
      _ => _Reconnect(account: account, onConnect: () => _connect(name)),
    };
  }
}

/// De quién es la plata y qué se autoriza.
class _Consent extends StatelessWidget {
  const _Consent({
    required this.bank,
    required this.ownership,
    required this.onOwnership,
    required this.payments,
    required this.onPayments,
    required this.accepted,
    required this.onAccepted,
    required this.tried,
    required this.onConnect,
  });

  final Institution bank;
  final Ownership ownership;
  final ValueChanged<Ownership> onOwnership;
  final bool payments;
  final ValueChanged<bool> onPayments;
  final bool accepted;
  final ValueChanged<bool> onAccepted;

  /// Ya se intentó seguir: los faltantes se marcan.
  final bool tried;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Conectar ${bank.name}',
    subtitle: 'Inti le pide permiso a ${bank.name} para mostrarte tu plata.',
    footer: ActionBar(
      primary: AppButton(label: 'Conectar ${bank.name}', onPressed: onConnect),
    ),
    children: [
      PermissionFacts(
        sees: 'Tu saldo y tus movimientos.',
        cannot: bank.supportsPayments
            ? 'Ver tu clave. Tampoco mover plata, si no lo permites abajo.'
            : 'Ver tu clave ni mover tu plata.',
        revoke: 'En la cuenta, abajo, toca "Desconectar". Cuando quieras.',
      ),
      const SizedBox(height: AppSpace.lg),
      OwnershipField(value: ownership, onChanged: onOwnership),
      if (bank.supportsPayments) ...[
        const SizedBox(height: AppSpace.md),
        SwitchTile(
          title: 'Permitir mover plata',
          subtitle:
              'Opcional. Para pagar tarjetas y pasar plata entre tus '
              'cuentas. Siempre te pedimos confirmar que eres tú.',
          value: payments,
          onChanged: onPayments,
        ),
      ],
      const SizedBox(height: AppSpace.xs),
      ConsentField(
        source: bank.name,
        value: accepted,
        onChanged: onAccepted,
        error: tried && !accepted
            ? 'Marca la autorización para continuar.'
            : null,
      ),
    ],
  );
}

/// Renovar el permiso: lo de siempre, sin volver a preguntar.
class _Reconnect extends ConsumerWidget {
  const _Reconnect({required this.account, required this.onConnect});

  final Account account;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = account;
    final name = a.institution;
    return AppPage(
      title: 'Reconectar $name',
      subtitle:
          'Venció el permiso. ${a.isCard ? 'Ves el dato' : 'Ves el saldo'} '
          '${dataAge(a.lastSync, ref.watch(nowProvider))}.',
      modal: true,
      footer: ActionBar(
        note: Text(
          'Al reconectar autorizas a Inti a seguir consultando tu información '
          'en $name.',
          style: AppTypography.small.copyWith(color: context.colors.inkMuted),
        ),
        primary: AppButton(label: 'Reconectar $name', onPressed: onConnect),
      ),
      children: [
        RowGroup(
          children: [
            RowTile(
              leading: const LeadingIcon(AppIcons.show),
              title: 'Es el mismo permiso de antes',
              subtitle:
                  'Ver ${a.isCard ? 'lo que debes' : 'tu saldo'} y tus '
                  'movimientos.',
            ),
            const RowTile(
              leading: LeadingIcon(AppIcons.lock),
              title: 'Inti no ve tu clave',
              subtitle: 'Ni la pide ni la guarda.',
            ),
          ],
        ),
      ],
    );
  }
}

/// Quedó conectada: la cuenta como se ve desde ahora.
class _Done extends ConsumerWidget {
  const _Done({
    required this.account,
    required this.title,
    required this.message,
    this.onAnother,
  });

  final Account? account;
  final String title;
  final String message;

  /// Volver a la lista para conectar otro banco.
  final VoidCallback? onAnother;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = account;
    final fresh = onAnother != null;
    return ConnectOutcome(
      state: StateView(
        mood: StateMood.success,
        title: title,
        message: message,
        extra: a == null
            ? null
            : AccountRow(account: a, now: ref.watch(nowProvider)),
        actionLabel: fresh && a != null ? 'Ver la cuenta' : 'Listo',
        onAction: () => fresh && a != null
            ? context.pushReplacement(Routes.account(a.id))
            : context.pop(),
        secondaryLabel: fresh ? 'Conectar otro banco' : null,
        onSecondary: onAnother,
      ),
    );
  }
}
