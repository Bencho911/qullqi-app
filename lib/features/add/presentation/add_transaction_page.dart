import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/add/domain/typed_amount.dart';
import 'package:inti/features/add/presentation/widgets/add_fields.dart';
import 'package:inti/features/add/presentation/widgets/day_field.dart';
import 'package:inti/features/add/presentation/widgets/details_sheet.dart';
import 'package:inti/features/add/presentation/widgets/whole_rows.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/category_suggestion.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/category_sheet.dart';

export 'package:inti/features/add/domain/add_prefill.dart';

/// Categorías a un toque, según el tipo. Las demás van en "Más".
const _quickExpense = ['mercado', 'transporte', 'salidas', 'hogar', 'salud'];
const _quickIncome = ['honorarios', 'entre-personas', 'otros'];

/// Registrar un gasto o un ingreso. Lo mínimo es cuánto y de qué cuenta; lo
/// demás ayuda a que los resúmenes digan la verdad y se puede dejar así.
class AddTransactionPage extends ConsumerStatefulWidget {
  const AddTransactionPage({required this.kind, super.key, this.prefill});

  /// Con cuál empieza; se puede cambiar arriba.
  final TransactionKind kind;
  final AddPrefill? prefill;

  @override
  ConsumerState<AddTransactionPage> createState() => _AddTransactionPageState();
}

class _AddTransactionPageState extends ConsumerState<AddTransactionPage>
    with BusyAction {
  late TransactionKind _kind = widget.kind;

  /// El monto, en la moneda de la cuenta elegida.
  late TypedAmount _amount = TypedAmount.pesos(widget.prefill?.amount);
  late Details _details = Details(
    title: widget.prefill?.title ?? '',
    note: widget.prefill?.note ?? '',
    nit: widget.prefill?.nit ?? '',
  );
  late String? _accountId = widget.prefill?.accountId;
  late String? _categoryId = widget.prefill?.categoryId;

  /// De dónde salió la categoría, si no la eligió la persona.
  late String? _why = _categoryId == null ? null : 'Por el nombre del comercio';
  Ownership? _ownership;

  /// Día en que fue; `null` es hoy.
  DateTime? _day;
  bool _tried = false;
  final RequestKey _request = RequestKey();

  @override
  void initState() {
    super.initState();
    _suggest();
  }

  bool get _expense => _kind == TransactionKind.expense;
  String get _noun => _expense ? 'gasto' : 'ingreso';

  /// Hay algo que se perdería al cerrar.
  bool get _dirty =>
      !_amount.isEmpty ||
      !_details.isEmpty ||
      _categoryId != null ||
      _accountId != widget.prefill?.accountId ||
      _ownership != null ||
      _day != null;

  /// Un ingreso no llega a una tarjeta de crédito.
  List<Account> _choices(List<Account> all) =>
      _expense ? all : all.where((a) => !a.isCard).toList();

  /// La elegida o la más probable: el efectivo, porque lo del banco llega
  /// solo, y si no hay, la primera de la vista.
  Account? _account(List<Account> all) {
    final choices = _choices(all);
    final scope = ref.read(scopeProvider);
    final visible = choices.where((a) => a.ownership.visibleIn(scope));
    return choices.where((a) => a.id == _accountId).firstOrNull ??
        visible.where((a) => a.kind == AccountKind.cash).firstOrNull ??
        visible.firstOrNull ??
        choices.firstOrNull;
  }

  String? _overdraft(Account? a) {
    final pesos = _amount.inPesos(a);
    if (!_expense || a == null || pesos == 0) return null;
    if (a.isCard && pesos > a.availableCredit) {
      return 'Es más que el cupo libre de tu tarjeta. Puedes guardarlo igual.';
    }
    if (!a.isCard && pesos > a.balance) {
      return 'Es más de lo que hay en ${a.shortName}. Puedes guardarlo igual.';
    }
    return null;
  }

  /// En otra moneda, cuánto es en pesos: es como suma en los resúmenes.
  String? _exchange(Account? a) {
    if (a == null || !a.isForeign) return null;
    final rate = 'a ${Cop.format(a.rate.round())} cada uno';
    return _amount.isEmpty
        ? 'En ${a.currency.label.toLowerCase()}, $rate.'
        : 'Son ${Cop.format(_amount.inPesos(a))}, $rate.';
  }

  void _setKind(TransactionKind kind) => setState(() {
    _kind = kind;
    _tried = false;
    // Las categorías de un gasto no son las de un ingreso.
    _categoryId = null;
    _suggest();
  });

  /// Propone la categoría según el comercio, sin pisar la que se eligió.
  void _suggest() {
    if (_categoryId != null && _why == null) return;
    final found = suggestCategory(
      _details.title,
      kind: _kind,
      rules: ref.read(categoryRulesProvider),
      history: ref.read(transactionsProvider).value ?? const [],
    );
    _categoryId = found?.categoryId;
    _why = found?.why;
  }

  Future<void> _editDetails() async {
    final seen = <String>{};
    final recent = (ref.read(transactionsProvider).value ?? const [])
        .where((t) => t.kind == _kind && t.hasMerchant && !t.needsReview)
        .map((t) => t.title)
        .where(seen.add)
        .take(6)
        .toList();
    final written = await editDetails(
      context,
      details: _details,
      kind: _kind,
      recent: recent,
    );
    if (written == _details || !mounted) return;
    setState(() {
      _details = written;
      _suggest();
    });
  }

  Future<void> _pickAccount(List<Account> all, Account? current) async {
    final id = await pickAccount(
      context,
      title: _expense ? '¿Con qué pagaste?' : '¿A dónde llegó?',
      accounts: _choices(all),
      selected: current?.id,
    );
    if (id != null && mounted) setState(() => _accountId = id);
  }

  Future<void> _moreCategories() async {
    final choice = await pickCategory(context, selected: _categoryId);
    if (choice != null && mounted) _setCategory(choice.id);
  }

  void _setCategory(String id) => setState(() {
    _categoryId = id;
    _why = null;
  });

  /// Sin comercio ni categoría, el nombre dice al menos qué fue.
  String _titleFor(Account a) {
    if (_details.title.isNotEmpty || _categoryId != null) return _details.title;
    final cash = a.kind == AccountKind.cash;
    return cash ? '${_kind.label} en efectivo' : _kind.label;
  }

  Future<void> _save(Account? account) async {
    setState(() => _tried = true);
    if (account == null && !ref.read(accountsProvider).hasValue) {
      showToast(
        context,
        'Tus cuentas aún no cargan. Espera un momento.',
        kind: ToastKind.failed,
      );
      return;
    }
    final amount = _amount.inPesos(account);
    if (amount == 0 || account == null) return revealErrors(context);
    // La pantalla se cierra; el aviso y "Deshacer" siguen en la de atrás.
    final lasting = lastingContext(context);
    final ledger = ref.read(ledgerProvider);
    final noun = _noun;
    final categoryId = _categoryId ?? Categories.other.id;
    final ownership = _ownership ?? account.ownership;
    final title = _titleFor(account);
    final note = _details.fullNote;
    late final Transaction saved;
    final ok = await runBusy(
      () async => saved = await ledger.record(
        kind: _kind,
        amount: amount,
        accountId: account.id,
        categoryId: categoryId,
        ownership: ownership,
        title: title,
        note: note,
        date: _day,
        // Si la respuesta se pierde, volver a tocar el botón no lo repite.
        requestId: _request.of((
          _kind,
          amount,
          account.id,
          categoryId,
          ownership,
          title,
          note,
          _day,
        )),
      ),
      failed: 'No pudimos guardar el $noun. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    context.finish();
    if (!lasting.mounted) return;
    showUndo(
      lasting,
      'Registramos el $noun en ${account.shortName}',
      undo: () => ledger.remove(saved),
      undone: 'Quitamos el $noun',
      failed: 'No pudimos deshacerlo. Elimínalo desde Movimientos.',
    );
  }

  @override
  Widget build(BuildContext context) {
    // Con el negocio oculto no se ofrecen sus cuentas: lo que se guardara ahí
    // no saldría en ninguna pantalla.
    final accounts = ref.watch(visibleAccountsProvider);
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar este $_noun?',
      confirmLabel: 'Descartar $_noun',
      child: accounts.value?.isEmpty ?? false
          ? AppPage.sky(
              title: 'Registrar $_noun',
              modal: true,
              header: const SizedBox.shrink(),
              children: [
                NoAccounts(
                  why: _expense
                      ? 'Un gasto sale de algún lado.'
                      : 'Un ingreso llega a algún lado.',
                ),
              ],
            )
          : _form(context, accounts),
    );
  }

  Widget _form(BuildContext context, AsyncValue<List<Account>> accounts) {
    final all = accounts.value ?? const <Account>[];
    final account = _account(all);
    final currency = account?.currency ?? Currency.cop;
    final digits = _amount.digitsIn(account);
    final large = isLargeText(context);
    final kindSwitch = Segmented<TransactionKind>(
      label: 'Qué vas a registrar',
      onSky: !large,
      dense: !large,
      options: const [
        Choice(TransactionKind.expense, 'Gasto'),
        Choice(TransactionKind.income, 'Ingreso'),
      ],
      selected: _kind,
      onSelected: _setKind,
    );
    final scanned = widget.prefill?.scanned ?? false;
    final detailsField = DetailsField(
      details: _details,
      expense: _expense,
      onTap: _editDetails,
    );
    return KeypadPage(
      title: 'Registrar $_noun',
      // Con texto grande no cabe en la barra y encabeza los datos.
      titleWidget: large ? null : SizedBox(width: 232, child: kindSwitch),
      amount: AmountDisplay(
        label: _expense ? '¿Cuánto gastaste?' : '¿Cuánto recibiste?',
        digits: digits,
        currency: currency,
        note: _exchange(account),
        error: _tried && _amount.inPesos(account) == 0
            ? 'Escribe cuánto fue.'
            : null,
      ),
      // Los billetes son pesos.
      belowAmount: account?.kind == AccountKind.cash && currency.isHome
          ? BanknoteBar(
              onAdd: (v) {
                final next = '${AmountInput.value(digits) + v}';
                if (next.length > AmountInput.maxDigits) return;
                setState(() => _amount = TypedAmount.typed(next));
              },
            )
          : null,
      fields: [
        WholeRows(
          children: [
            if (large)
              Padding(
                padding: AppSpace.side.copyWith(bottom: AppSpace.sm),
                child: kindSwitch,
              ),
            if (scanned)
              const Padding(
                padding: EdgeInsets.only(bottom: AppSpace.xs),
                child: InlineNotice(
                  icon: AppIcons.scan,
                  title: 'Esto leímos de tu factura',
                  message: 'Mira que el valor y el comercio estén bien.',
                ),
              ),
            // Lo leído de la factura va primero: es lo que hay que comprobar.
            if (scanned) ...[detailsField, const RowDivider()],
            PaidWithField(
              accounts: accounts,
              label: _expense ? 'Pagaste con' : 'Llegó a',
              account: account,
              missing: _tried && account == null,
              warning: _overdraft(account),
              onTap: () => _pickAccount(all, account),
            ),
            if (!scanned) ...[const RowDivider(), detailsField],
            const SizedBox(height: AppSpace.xxs),
            CategoryField(
              quick: _expense ? _quickExpense : _quickIncome,
              selected: _categoryId,
              why: _why,
              onSelected: _setCategory,
              onMore: _moreCategories,
            ),
            DayField(
              value: _day,
              now: ref.watch(nowProvider),
              onChanged: (d) => setState(() => _day = d),
            ),
            if (account != null)
              OwnershipStrip(
                value: _ownership ?? account.ownership,
                onChanged: (o) => setState(() => _ownership = o),
              ),
            if (large) const SizedBox(height: AppSpace.md),
          ],
        ),
      ],
      keypad: AmountKeypad(
        digits: digits,
        currency: currency,
        onChanged: (d) => setState(() => _amount = TypedAmount.typed(d)),
      ),
      action: AppButton(
        label: 'Registrar $_noun',
        loading: busy,
        loadingLabel: 'Guardando…',
        onPressed: () => _save(account),
      ),
    );
  }
}
