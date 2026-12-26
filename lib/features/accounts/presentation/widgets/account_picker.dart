import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/account_request.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';

/// Cuánto hay (o cuánto se debe) en una cuenta, en una frase corta.
String accountHolds(Account a) => a.isCard
    ? 'Debes ${Cop.format(a.debt)}'
    : 'Tienes ${Cop.format(a.balance)}';

/// Abre "Conectar un banco" y espera la cuenta: devuelve su id, o `null` si se
/// cerró sin agregar ninguna. Al terminar se vuelve a donde estaba.
Future<String?> requestAccount(BuildContext context) =>
    GoRouter.of(context)
        .push<String>(Routes.connectAccount, extra: const AccountRequest());

/// Lo que se tocó en la hoja, si no fue una cuenta para elegir.
enum _Detour { add, reconnect }

/// Abre la lista de cuentas para elegir una, con lo que hay en cada una.
/// Devuelve su id.
///
/// Al final deja agregar otra, para no salir a buscar dónde se hace: al
/// terminar vuelve aquí y la devuelve, aunque no estuviera en [accounts].
///
/// - [extra] es una respuesta que no es una cuenta ("Ya está en mis
///   movimientos"). Quien la usa distingue las dos por el id, así que con ella
///   una cuenta recién agregada no se devuelve: se vuelve a preguntar.
/// - [reconnects]: la cuenta no sirve con el permiso vencido (de ahí va a salir
///   plata). Tocarla lleva a renovarlo y vuelve con ella.
/// - [note] explica por qué falta alguna, y [addHint], qué cuentas sirven.
Future<String?> pickAccount(
  BuildContext context, {
  required String title,
  required List<Account> accounts,
  String? selected,
  PickOption<String>? extra,
  bool reconnects = false,
  String? note,
  String addHint = 'Un banco, una billetera o efectivo',
}) async {
  // La hoja se cierra antes de seguir: lo que venga se abre desde aquí.
  final router = GoRouter.of(context);
  final answer = await showAppSheet<(_Detour?, String?)>(
    context,
    title: title,
    builder: (context) => _AccountList(
      accounts: accounts,
      selected: selected,
      extra: extra,
      reconnects: reconnects,
      note: note,
      addHint: addHint,
    ),
  );
  if (answer == null) return null;
  final (detour, id) = answer;
  const request = AccountRequest();
  switch (detour) {
    case null:
      return id;
    case _Detour.reconnect:
      return await router.push<String>(Routes.reconnect(id!), extra: request);
    case _Detour.add:
      final added = await router.push<String>(
        Routes.connectAccount,
        extra: request,
      );
      return extra == null ? added : null;
  }
}

class _AccountList extends ConsumerWidget {
  const _AccountList({
    required this.accounts,
    required this.selected,
    required this.extra,
    required this.reconnects,
    required this.note,
    required this.addHint,
  });

  final List<Account> accounts;
  final String? selected;
  final PickOption<String>? extra;
  final bool reconnects;
  final String? note;
  final String addHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    // Con el negocio oculto, elegir una suya guardaría algo que no sale en
    // ninguna pantalla.
    final business = ref.watch(currentUserProvider).hasBusiness;
    void answer(_Detour? detour, [String? id]) =>
        Navigator.of(context).pop((detour, id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(
          children: [
            for (final a in accounts)
              if (business || a.ownership == Ownership.personal)
                _AccountOption(
                  account: a,
                  now: now,
                  selected: a.id == selected,
                  onTap: () {
                    Haptics.select();
                    final expired = a.status == ConnectionStatus.needsReconnect;
                    answer(
                      reconnects && expired ? _Detour.reconnect : null,
                      a.id,
                    );
                  },
                ),
            if (extra case final other?)
              RowTile(
                leading: other.leading,
                title: other.title,
                subtitle: other.subtitle,
                selected: other.value == selected,
                showChevron: false,
                trailing: _ChosenMark(chosen: other.value == selected),
                onTap: () {
                  Haptics.select();
                  answer(null, other.value);
                },
              ),
            RowTile(
              leading: const LeadingIcon(AppIcons.add),
              title: 'Agregar una cuenta',
              subtitle: addHint,
              onTap: () => answer(_Detour.add),
            ),
          ],
        ),
        if (note case final text?)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: SectionNote(text),
          ),
      ],
    );
  }
}

/// Una cuenta para elegir: cuál es, de quién y cuánto hay. Si venció el
/// permiso, dice de cuándo es ese saldo: no es el de hoy.
class _AccountOption extends StatelessWidget {
  const _AccountOption({
    required this.account,
    required this.now,
    required this.selected,
    required this.onTap,
  });

  final Account account;
  final DateTime now;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = account;
    final expired = a.status == ConnectionStatus.needsReconnect;
    final business = a.ownership == Ownership.business;
    final amount = a.isCard ? a.debt : a.balance;
    final of = a.isCard ? 'Dato' : 'Saldo';
    final subtitle = expired
        ? 'Venció el permiso. $of ${dataAge(a.lastSync, now)}'
        : a.isCard
        ? 'Lo que debes'
        // "Efectivo, efectivo" no dice nada.
        : a.secondaryLine == a.institution
        ? 'La llevas tú'
        : a.secondaryLine;
    return RowTile(
      leading: AccountBadge(a),
      title: a.shortName,
      titleMaxLines: 4,
      subtitle: subtitle,
      subtitleColor: expired ? c.danger : null,
      tags: [if (business) const Tag('Negocio', tone: TagTone.business)],
      value: MoneyText(
        amount,
        key: ValueKey(a.id),
        color: expired ? c.inkMuted : null,
      ),
      selected: selected,
      showChevron: false,
      trailing: _ChosenMark(chosen: selected),
      semanticLabel: Cop.spokenRow([
        a.spokenName,
        if (expired) subtitle else if (!a.isCard) a.spokenLine,
        '${a.isCard ? 'Debes' : 'Tienes'} ${Cop.spoken(amount)}',
        if (business) 'Negocio',
      ]),
      onTap: onTap,
    );
  }
}

/// La marca de la elegida. Su espacio se reserva en todas: las cifras alinean.
class _ChosenMark extends StatelessWidget {
  const _ChosenMark({required this.chosen});

  final bool chosen;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: AppSize.icon,
    child: chosen ? Icon(AppIcons.check, color: context.colors.action) : null,
  );
}

/// Campo que muestra la cuenta elegida y abre el selector al tocarlo.
class AccountField extends StatelessWidget {
  const AccountField({
    required this.label,
    required this.account,
    required this.onTap,
    super.key,
    this.error,
    this.warning,
  });

  /// "Desde", "Hacia", "¿De qué cuenta salió?".
  final String label;
  final Account? account;
  final VoidCallback onTap;

  /// Problema que impide seguir (p. ej. saldo insuficiente al mover).
  final String? error;

  /// Aviso que no bloquea (p. ej. un gasto mayor que el saldo).
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final a = account;
    return PickField(
      label: label,
      value: a?.shortName ?? 'Elige una cuenta',
      placeholder: a == null,
      detail: a == null ? null : accountHolds(a),
      semanticValue: a == null
          ? 'Sin elegir'
          : '${a.spokenName}. ${a.isCard ? 'Debes' : 'Tienes'} '
                '${Cop.spoken(a.isCard ? a.debt : a.balance)}',
      leading: a == null ? const LeadingIcon(AppIcons.wallet) : AccountBadge(a),
      error: error,
      warning: warning,
      onTap: onTap,
    );
  }
}

/// Contenido de una pantalla que necesita al menos una cuenta: carga, error,
/// "aún no tienes cuentas" (con salida) o el contenido.
class AccountsGate extends ConsumerWidget {
  const AccountsGate({required this.builder, super.key, this.why});

  final Widget Function(List<Account> accounts) builder;

  /// Para qué hace falta una cuenta, si no hay ninguna ("Un gasto sale de una
  /// cuenta.").
  final String? why;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    value: ref.watch(accountsProvider),
    what: 'tus cuentas',
    onRetry: () => ref.invalidate(accountsProvider),
    builder: (accounts) =>
        accounts.isEmpty ? NoAccounts(why: why) : builder(accounts),
  );
}

/// Sin cuentas no hay de dónde sacar la plata: crea el efectivo en un toque o
/// lleva a conectar un banco. La pantalla que lo muestra sigue sola en cuanto
/// la cuenta existe.
class NoAccounts extends ConsumerStatefulWidget {
  const NoAccounts({super.key, this.why});

  final String? why;

  @override
  ConsumerState<NoAccounts> createState() => _NoAccountsState();
}

class _NoAccountsState extends ConsumerState<NoAccounts> with BusyAction {
  final _key = RequestKey();

  Future<void> _useCash() => runBusy(
    () => ref
        .read(accountsRepositoryProvider)
        .addManual(
          name: 'Efectivo',
          kind: AccountKind.cash,
          balance: 0,
          ownership: Ownership.personal,
          requestId: _key.of('efectivo'),
        ),
    failed: 'No pudimos crear la cuenta de efectivo. Intenta de nuevo.',
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: StateView(
      title: '¿Dónde tienes la plata?',
      message:
          '${widget.why ?? 'Para esto hace falta una cuenta.'} Empieza con el '
          'efectivo que llevas o conecta tu banco.',
      actionLabel: 'Usar efectivo',
      busyLabel: busy ? 'Creando…' : null,
      onAction: _useCash,
      secondaryLabel: 'Conectar un banco',
      // La pantalla sigue sola en cuanto la cuenta existe.
      onSecondary: () => requestAccount(context),
    ),
  );
}
