import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/account_request.dart';

/// Tipos que se pueden llevar a mano, del más común al menos.
const List<AccountKind> _kinds = [
  AccountKind.cash,
  AccountKind.savings,
  AccountKind.checking,
  AccountKind.wallet,
];

/// Agregar una cuenta a mano: efectivo, una cooperativa o un banco que no se
/// conecta. Su saldo cambia con lo que la persona registra.
///
/// Si quien la abrió espera la cuenta ([AccountRequest]), empieza con lo que ya
/// se sabe de ella y al guardar vuelve ahí; si no, abre su detalle.
class ManualAccountPage extends ConsumerStatefulWidget {
  const ManualAccountPage({super.key});

  @override
  ConsumerState<ManualAccountPage> createState() => _ManualAccountPageState();
}

class _ManualAccountPageState extends ConsumerState<ManualAccountPage>
    with BusyAction {
  late final AccountRequest? _request = AccountRequest.of(context);
  final _key = RequestKey();

  /// La primera cuenta a mano casi siempre es el efectivo.
  late final AccountKind _firstKind =
      _request?.kind ??
      ((ref.read(accountsProvider).value ?? const <Account>[]).any(
            (a) => a.kind == AccountKind.cash,
          )
          ? AccountKind.savings
          : AccountKind.cash);
  late final String _firstName =
      _request?.name ??
      (_firstKind == AccountKind.cash ? AccountKind.cash.label : '');
  late final Ownership _firstOwnership =
      _request?.ownership ??
      (ref.read(scopeProvider) == Scope.business
          ? Ownership.business
          : Ownership.personal);

  late final _name = TextEditingController(text: _firstName);
  final _last4 = TextEditingController();
  final _balanceFocus = FocusNode();
  final _last4Focus = FocusNode();
  late AccountKind _kind = _firstKind;
  late Ownership _ownership = _firstOwnership;
  Currency _currency = Currency.cop;

  /// Lo que hay, en la moneda elegida: con centavos si los lleva.
  num? _balance;
  bool _tried = false;

  bool get _isCash => _kind == AccountKind.cash;

  @override
  void dispose() {
    _name.dispose();
    _last4.dispose();
    _balanceFocus.dispose();
    _last4Focus.dispose();
    super.dispose();
  }

  String? get _nameError => _name.text.trim().length < 2
      ? 'Escribe cómo la llamas, por ejemplo «Confiar».'
      : null;

  /// El saldo se guarda en pesos, al cambio de referencia.
  int get _inPesos => ExchangeRates.toCop(_balance ?? 0, _currency);

  bool get _dirty =>
      _name.text != _firstName ||
      _last4.text.isNotEmpty ||
      (_balance ?? 0) > 0 ||
      _kind != _firstKind ||
      _currency != Currency.cop ||
      _ownership != _firstOwnership;

  void _pickKind(AccountKind kind) => setState(() {
    // El nombre "Efectivo" lo pusimos nosotros: solo sirve para el efectivo.
    final ours = _name.text.isEmpty || _name.text == AccountKind.cash.label;
    if (ours) {
      _name.text = kind == AccountKind.cash ? AccountKind.cash.label : '';
    }
    _kind = kind;
  });

  void _pickCurrency(Currency currency) => setState(() {
    _currency = currency;
    // Los pesos van sin centavos: se guarda lo que se ve.
    if (currency.isHome) _balance = _balance?.truncate();
  });

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_nameError != null) return revealErrors(context);
    final last4 = _isCash ? '' : _last4.text;
    late final Account account;
    final ok = await runBusy(
      () async => account = await ref
          .read(accountsRepositoryProvider)
          .addManual(
            name: _name.text,
            kind: _kind,
            balance: _inPesos,
            ownership: _ownership,
            last4: last4,
            currency: _currency,
            requestId: _key.of((
              _name.text,
              _kind,
              _inPesos,
              _ownership,
              last4,
              _currency,
            )),
          ),
      failed: 'No pudimos agregar la cuenta. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    final request = _request;
    if (request?.quiet ?? false) {
      Haptics.commit();
    } else {
      showToast(context, 'Agregamos ${account.shortName}');
    }
    request == null
        ? context.finishTo(Routes.account(account.id))
        : context.finish(account.id);
  }

  @override
  Widget build(BuildContext context) {
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar esta cuenta?',
      confirmLabel: 'Descartar cuenta',
      child: AppPage(
        title: 'Cuenta a mano',
        subtitle: 'Llevas tú el saldo: cambia con lo que registras.',
        modal: true,
        footer: ActionBar(
          primary: AppButton(
            label: 'Agregar cuenta',
            loading: busy,
            loadingLabel: 'Agregando…',
            onPressed: _save,
          ),
        ),
        children: [
          const FieldLabel('¿Qué tipo de cuenta es?'),
          ChoiceChips<AccountKind>(
            label: '¿Qué tipo de cuenta es?',
            options: [for (final k in _kinds) Choice(k, k.label)],
            selected: _kind,
            onSelected: _pickKind,
          ),
          const SizedBox(height: AppSpace.md),
          AppField(
            label: '¿Cómo la llamas?',
            controller: _name,
            hint: _isCash ? 'Ej. Billetera, alcancía' : 'Ej. Confiar',
            error: _tried ? _nameError : null,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _balanceFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            // Otra moneda es otra cifra: el campo arranca con su signo.
            key: ValueKey(_currency),
            label: _isCash ? '¿Cuánto tienes hoy?' : '¿Cuánto hay hoy?',
            initial: _balance,
            prefix: _currency.isHome ? r'$' : _currency.code,
            focusNode: _balanceFocus,
            help: (_balance ?? 0) == 0
                ? 'Puedes dejarlo en cero y registrar después.'
                : _currency.isHome
                ? null
                : 'Son ${Cop.format(_inPesos)}, al cambio de referencia de '
                      '${Cop.format(ExchangeRates.of(_currency).round())}.',
            textInputAction: _isCash
                ? TextInputAction.done
                : TextInputAction.next,
            onChanged: (v) => setState(() => _balance = v),
            onExact: _currency.isHome
                ? null
                : (v) => setState(() => _balance = v),
            onSubmitted: (_) =>
                _isCash ? hideKeyboard() : _last4Focus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.md),
          const FieldLabel('Moneda'),
          ChoiceChips<Currency>(
            label: 'Moneda',
            options: [
              for (final m in Currency.values)
                Choice(m, m.isHome ? 'Pesos' : m.label),
            ],
            selected: _currency,
            onSelected: _pickCurrency,
          ),
          if (!_isCash) ...[
            const SizedBox(height: AppSpace.md),
            AppField(
              label: 'Últimos 4 dígitos (opcional)',
              controller: _last4,
              focusNode: _last4Focus,
              hint: '0000',
              help: 'Para reconocerla si tienes varias.',
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          OwnershipField(
            value: _ownership,
            onChanged: (o) => setState(() => _ownership = o),
          ),
        ],
      ),
    );
  }
}
