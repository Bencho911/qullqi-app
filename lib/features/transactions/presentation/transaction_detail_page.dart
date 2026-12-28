import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/anomalies/data/anomalies_provider.dart';
import 'package:inti/features/anomalies/presentation/anomaly_notice.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/commitments/domain/open_commitments.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/merchant_history.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';
import 'package:inti/features/transactions/presentation/category_sheet.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/merchant_bars.dart';
import 'package:inti/features/transactions/presentation/widgets/transfer_question.dart';

/// Las otras veces que pasó lo mismo. Se calcula al cambiar los datos, no en
/// cada cuadro.
final ProviderFamily<MerchantHistory?, String> _historyProvider = Provider
    .autoDispose
    .family<MerchantHistory?, String>((ref, id) {
      final all = ref.watch(transactionsProvider).value ?? const [];
      final t = all.where((t) => t.id == id).firstOrNull;
      return t == null ? null : MerchantHistory.of(t, all);
    });

/// Un movimiento: qué fue, y lo que se puede corregir para que los resúmenes
/// digan la verdad.
class TransactionDetailPage extends ConsumerWidget {
  const TransactionDetailPage({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tx = ref.watch(transactionByIdProvider(id));
    void retry() => retryAll(ref, [transactionsProvider]);
    return switch (tx) {
      AsyncValue(value: final t?) => _Detail(t: t),
      AsyncValue(hasValue: true) => AppPage.sky(
        title: 'Movimiento',
        header: const SizedBox.shrink(),
        children: [
          StateView(
            mood: StateMood.nothing,
            title: 'Este movimiento ya no está',
            message:
                'Lo eliminaste o cambió en tu banco. Los demás siguen ahí.',
            actionLabel: 'Ver movimientos',
            onAction: () => context.go(Routes.transactions),
          ),
        ],
      ),
      // La carga tiene la forma de lo que llega: la cifra arriba y sus datos.
      _ => AppPage.sky(
        title: 'Movimiento',
        header: tx.hasError ? const SizedBox.shrink() : const SkySkeleton(),
        children: [
          AsyncView(
            value: tx,
            what: 'el movimiento',
            onRetry: retry,
            loading: Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: SkeletonRows(count: 3, onRetry: retry),
            ),
            builder: (_) => const SizedBox.shrink(),
          ),
        ],
      ),
    };
  }
}

/// Cómo quedó todo al eliminar [t]. Si con él se cobró o se pagó algo, se dice
/// que otra vez se debe.
String _removed(Transaction t, Reopened reopened) {
  final (:invoices, :bill, undo: _) = reopened;
  final fixed = isCommitmentPayment(t.id);
  if (invoices.isEmpty && bill == null && !fixed) {
    return 'Eliminamos ${t.title}';
  }
  return sentences([
    'Eliminamos el pago',
    if (fixed) '${t.title} vuelve a quedar por pagar',
    for (final i in invoices)
      'La factura ${i.number} vuelve a quedar pendiente',
    if (bill != null) 'Le sigues debiendo a ${bill.supplier}',
  ]);
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail({required this.t});

  final Transaction t;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> with BusyAction {
  late final TextEditingController _note = TextEditingController(
    text: _savedNote,
  );

  /// Lo que la persona tiene escrito en la nota guardada.
  late String _savedNote = _ownNote(_t);

  /// Lo último que se mandó a guardar: la pantalla responde al toque, no al
  /// servidor, y un segundo cambio parte del primero en vez de pisarlo.
  Transaction? _sent;

  /// Qué se respondió sobre el traslado, mientras se guarda.
  bool? _answer;

  /// La otra cuenta del traslado, si se eligió antes de responder.
  Account? _other;

  /// La categoría que tenía antes de marcarlo aquí como traslado: quien se
  /// corrige no la pierde.
  String? _categoryBefore;

  Transaction get _t => _sent ?? widget.t;

  bool get _noteChanged => _note.text.trim() != _savedNote;

  /// Las facturas que pagó este depósito.
  static List<Invoice> _paidBy(Transaction t, List<Invoice>? all) =>
      invoicesPaidBy(t, (all ?? const []).where((i) => i.paidOn != null));

  /// La nota sin la frase que une el depósito con sus facturas ("Factura
  /// F-0041"): eso lo dice su propia fila. A la vista en el campo, cambiar la
  /// nota la borraba y la factura se quedaba sin su pago.
  String _ownNote(Transaction t) {
    final note = t.note ?? '';
    final own = _paidBy(
      t,
      ref.read(invoicesProvider).value,
    ).fold(note, withoutPaymentNote);
    // El punto del final lo puso la unión de las dos frases.
    return own == note ? own : own.replaceFirst(RegExp(r'(?<!\.)\.$'), '');
  }

  /// La nota guardada cambió por fuera del campo (se deshizo algo, llegaron las
  /// facturas): el campo la sigue, si no hay nada a medio escribir.
  void _followNote() {
    // La guardada, no la que va en camino: si esa falla, lo escrito sigue ahí.
    final next = _ownNote(widget.t);
    if (next == _savedNote) return;
    if (!_noteChanged) _note.text = next;
    _savedNote = next;
  }

  /// Lo que se guarda: [written] y la frase que lo une con sus facturas. Sin
  /// saber cuáles son no se guarda nada.
  Future<String> _noteWith(String written) async {
    final note = _t.note ?? '';
    if (!_t.isIncome || note.isEmpty) return written;
    if (ref.read(invoicesProvider).failed) ref.invalidate(invoicesProvider);
    final paid = _paidBy(_t, await ref.read(invoicesProvider.future));
    return sentences([
      paid.fold(written, withoutPaymentNote),
      for (final i in paid)
        if (withoutPaymentNote(note, i) != note) paymentNote(i),
    ]);
  }

  /// Muestra [after] mientras [save] lo guarda.
  Future<T> _showing<T>(Transaction after, Future<T> Function() save) async {
    if (mounted) setState(() => _sent = after);
    try {
      return await save();
    } finally {
      // Si mientras tanto se cambió otra cosa, lo que manda es eso.
      if (mounted && identical(_sent, after)) setState(() => _sent = null);
    }
  }

  Future<void> _change(Transaction after, {required String done}) {
    final before = _t;
    return _showing(
      after,
      () => saveTransaction(
        context,
        ref,
        before: before,
        after: after,
        done: done,
      ),
    );
  }

  @override
  void didUpdateWidget(_Detail old) {
    super.didUpdateWidget(old);
    _followNote();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _changeCategory() async {
    final t = _t;
    final choice = await pickCategory(
      context,
      selected: t.categoryId,
      merchant: t.hasMerchant ? t.title : null,
    );
    if (choice == null || !mounted) return;
    if (!choice.always && choice.id == t.categoryId) return;
    final name = Categories.byId(choice.id).name;
    if (!choice.always) {
      await _change(_t.copyWith(categoryId: choice.id), done: 'Quedó en $name');
      return;
    }
    final ledger = ref.read(ledgerProvider);
    final rules = ref.read(categoryRulesProvider.notifier);
    final rule = CategoryRule(keyword: t.title, categoryId: choice.id);
    // La que hubiera para este comercio, por si se deshace.
    final replaced = ref
        .read(categoryRulesProvider)
        .where((r) => r.id == rule.id)
        .firstOrNull;
    final before = _t;
    final after = before.copyWith(categoryId: choice.id);
    await _showing(
      after,
      () => changeAndTell(
        context,
        () async {
          await ledger.change(before, after);
          await rules.add(keyword: rule.keyword, categoryId: rule.categoryId);
        },
        done: 'Desde ahora, siempre en $name',
        undo: () async {
          await ledger.change(after, before);
          await (replaced == null
              ? rules.remove(rule.id)
              : rules.add(
                  keyword: replaced.keyword,
                  categoryId: replaced.categoryId,
                ));
        },
        undone: '${t.title} quedó como estaba, sin la regla',
      ),
    );
  }

  Future<void> _changeOwnership(Ownership o) =>
      _change(_t.copyWith(ownership: o), done: 'Ahora cuenta en ${o.label}');

  List<Account> get _accounts =>
      ref.read(visibleAccountsProvider).value ?? const [];

  Account? get _known =>
      _other ?? TransferGuess.of(_t, _accounts).otherThan(_t);

  Future<Account?> _askOther() => pickTransferAccount(
    context,
    transaction: _t,
    accounts: _accounts,
    current: _known,
  );

  Future<void> _resolve({required bool isTransfer, Account? other}) async {
    setState(() => _answer = isTransfer);
    final counts = _t.comesIn ? 'ingreso' : 'gasto';
    if (isTransfer && !_t.isTransfer) _categoryBefore = _t.categoryId;
    final after = resolveTransfer(
      _t,
      isTransfer: isTransfer,
      other: other,
      categoryId: _categoryBefore,
    );
    if (isTransfer && _t.isIncome) {
      await _stopBeingIncome(after);
    } else {
      await _change(
        after,
        done: isTransfer ? 'Ya no cuenta como $counts' : 'Cuenta como $counts',
      );
    }
    if (mounted) {
      setState(() {
        _answer = null;
        _other = null;
      });
    }
  }

  /// No era un ingreso: si con él se había pagado una factura, vuelve a
  /// deberse, y se dice.
  Future<void> _stopBeingIncome(Transaction transfer) async {
    final before = _t;
    // Sin la frase que nombra la factura: lo que se cambie mientras tanto no se
    // la devuelve.
    final after = transfer.copyWith(note: _ownNote(before));
    final ledger = ref.read(businessLedgerProvider);
    final lasting = lastingContext(context);
    late final Reopened reopened;
    var corrected = false;
    final ok = await _showing(
      after,
      () => runOrExplain(lasting, () async {
        reopened = await ledger.becameTransfer(before, after);
        corrected = !_t.isTransfer;
      }, failed: 'No pudimos guardar el cambio. Intenta de nuevo.'),
    );
    if (!ok || !lasting.mounted) return;
    final news = [
      if (!corrected) 'Ya no cuenta como ingreso',
      for (final i in reopened.invoices)
        'La factura ${i.number} vuelve a quedar pendiente',
    ];
    // Se corrigió mientras se guardaba: vuelve a contar, y ya se dijo.
    if (news.isEmpty) return;
    showUndo(
      lasting,
      sentences(news),
      undo: reopened.undo,
      undone: '${before.title} quedó como estaba',
    );
  }

  /// "Fue un traslado": sin saber a dónde llegó, el patrimonio quedaría corto.
  Future<void> _markTransfer() async {
    final other = _known ?? await _askOther();
    if (other == null || !mounted) return;
    await _resolve(isTransfer: true, other: other);
  }

  /// Corrige la otra cuenta de un traslado. Si todavía no se ha dicho que lo
  /// es, espera a la respuesta.
  Future<void> _pickOther() async {
    final other = await _askOther();
    if (other == null || !mounted) return;
    if (_t.needsReview) {
      setState(() => _other = other);
      return;
    }
    await _change(
      _t.copyWith(counterpartId: () => other.id),
      done: _t.comesIn
          ? 'Salió de ${other.shortName}'
          : 'Llegó a ${other.shortName}',
    );
  }

  Future<void> _saveNote() async {
    hideKeyboard();
    final note = _note.text.trim();
    final ledger = ref.read(ledgerProvider);
    late Transaction saved;
    final ok = await runBusy(() async {
      final written = await _noteWith(note);
      final before = _t;
      saved = before.copyWith(note: written);
      // Lo que se cambie mientras tanto ya la lleva.
      await _showing(saved, () => ledger.change(before, saved));
    }, failed: 'No pudimos guardar la nota. Sigue escrita aquí.');
    if (!ok || !mounted) return;
    setState(() {
      _savedNote = _ownNote(saved);
      if (_note.text.trim() == note) _note.text = _savedNote;
    });
    showToast(context, note.isEmpty ? 'Quitamos la nota' : 'Guardamos la nota');
  }

  Future<void> _delete() async {
    final t = _t;
    final ledger = ref.read(businessLedgerProvider);
    final lasting = lastingContext(context);
    context.leave();
    late final Reopened reopened;
    final ok = await runOrExplain(
      lasting,
      () async => reopened = await ledger.removeMovement(t),
      failed: 'No pudimos eliminar ${t.title}. Sigue en tus movimientos.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      _removed(t, reopened),
      undo: reopened.undo,
      undone: '${t.title} volvió a tus movimientos',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final all = ref.watch(accountsProvider).value ?? const <Account>[];
    final account = all.where((a) => a.id == t.accountId).firstOrNull;
    // La otra cuenta de un traslado se busca entre las que se pueden ver: con
    // el negocio oculto, lo que se muestra es lo mismo que se guarda.
    final visible =
        ref.watch(visibleAccountsProvider).value ?? const <Account>[];
    final accounts = [
      ?account,
      for (final a in visible)
        if (a.id != t.accountId) a,
    ];
    final anomaly = (ref.watch(anomaliesProvider).value ?? const [])
        .where((a) => a.transaction.id == t.id)
        .firstOrNull;
    final history = ref.watch(_historyProvider(t.id));
    if (t.isIncome) {
      ref.listen(invoicesProvider, (_, _) => setState(_followNote));
    }
    // Con el negocio oculto no se nombra lo que hay en él.
    final paid = t.isIncome && ref.watch(currentUserProvider).hasBusiness
        ? _paidBy(t, ref.watch(invoicesProvider).value)
        : const <Invoice>[];
    final transfer = t.isTransfer;
    // Lo que se movió desde Inti se sabe de seguro: no hay nada que corregir.
    final sure = t.source == TransactionSource.inti;
    return DiscardGuard(
      dirty: _noteChanged,
      busy: busy,
      title: '¿Descartar la nota?',
      confirmLabel: 'Descartar nota',
      message: 'Lo que escribiste no se ha guardado.',
      child: AppPage.sky(
        title: _nameOf(t),
        header: _Header(t: t, history: history),
        footer: _noteChanged
            ? ActionBar(
                primary: AppButton(
                  label: 'Guardar nota',
                  loading: busy,
                  loadingLabel: 'Guardando…',
                  onPressed: _saveNote,
                ),
              )
            : t.needsReview
            ? TransferAnswer(
                income: t.comesIn,
                saving: _answer,
                locked: _answer != null,
                onAnswer: ({required isTransfer}) =>
                    unawaited(_resolve(isTransfer: isTransfer, other: _known)),
              )
            : null,
        children: [
          if (history != null) MerchantGround(history: history),
          FreshnessNotice(accountSources),
          if (anomaly != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: AnomalyNotice(
                anomaly: anomaly,
                institution: account?.institution,
              ),
            ),
          if (t.needsReview)
            TransferQuestion(
              transaction: t,
              accounts: accounts,
              known: ref.watch(accountsProvider).hasValue,
              other: _other,
              onPick: _answer != null ? null : () => unawaited(_pickOther()),
            )
          else if (transfer)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.lg),
              child: TransferRoute(
                transaction: t,
                accounts: accounts,
                known: ref.watch(accountsProvider).hasValue,
                onPick: sure ? null : () => unawaited(_pickOther()),
              ),
            )
          else ...[
            const SizedBox(height: AppSpace.xs),
            PickField(
              label: 'Categoría',
              value: t.category.name,
              leading: CategoryIcon(t.category),
              onTap: _changeCategory,
            ),
            const RowDivider(),
            _AccountRow(
              verb: t.kind == TransactionKind.income
                  ? 'Llegó a'
                  : 'Pagaste con',
              account: account,
              known: ref.watch(accountsProvider).hasValue,
            ),
            for (final i in paid) ...[
              const RowDivider(),
              RowTile(
                leading: const LeadingIcon(AppIcons.invoice),
                title: 'Pagó la factura ${i.number}',
                subtitle: i.client,
                onTap: () => context.push(Routes.invoice(i.id)),
              ),
            ],
          ],
          const SizedBox(height: AppSpace.md),
          OwnershipField(
            value: t.ownership,
            onChanged: (o) => unawaited(_changeOwnership(o)),
          ),
          const SizedBox(height: AppSpace.lg),
          AppField(
            label: 'Nota',
            controller: _note,
            hint: 'Ej. almuerzo con un cliente',
            multiline: true,
            maxLength: 140,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpace.lg),
          if (!t.needsReview && !sure)
            RowGroup(
              children: [
                if (transfer)
                  RowTile(
                    leading: LeadingIcon(
                      t.incoming ? AppIcons.income : AppIcons.expense,
                    ),
                    title: 'No fue un traslado',
                    subtitle: t.incoming
                        ? 'Vuelve a contar como ingreso'
                        : 'Vuelve a contar como gasto',
                    showChevron: false,
                    onTap: () => _resolve(isTransfer: false),
                  )
                else ...[
                  // Lo que se anotó al cobrar se corrige en su factura, que
                  // está arriba.
                  if (!isInvoicePayment(t.id))
                    RowTile(
                      leading: const LeadingIcon(AppIcons.transfer),
                      title: 'Fue un traslado entre tus cuentas',
                      subtitle: t.comesIn
                          ? 'Deja de contar como ingreso'
                          : 'Un retiro del cajero, por ejemplo. Deja de contar '
                                'como gasto',
                      showChevron: false,
                      onTap: () => unawaited(_markTransfer()),
                    ),
                  if (t.hasMerchant)
                    RowTile(
                      leading: const LeadingIcon(AppIcons.rules),
                      title: 'Crear una regla con este comercio',
                      subtitle: 'También cambia lo que ya tienes de ahí',
                      onTap: () => context.push(
                        Routes.newRuleFor(
                          keyword: t.title,
                          categoryId: t.categoryId,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          const SizedBox(height: AppSpace.md),
          if (t.canDelete)
            Center(
              child: AppButton.text(
                label: 'Eliminar movimiento',
                icon: AppIcons.delete,
                color: context.colors.danger,
                onPressed: _delete,
              ),
            )
          else if (sure)
            TrustNote(
              t.pending && daysBetween(t.date, ref.watch(nowProvider)) <= 0
                  ? 'Lo moviste desde Inti. El banco dijo que llega hoy.'
                  : 'Lo moviste desde Inti: ya pasó en tu banco y no se puede '
                        'eliminar.',
              icon: AppIcons.transfer,
            )
          else
            const TrustNote(
              'Lo trajo tu banco: puedes clasificarlo, pero no eliminarlo.',
              icon: AppIcons.bank,
            ),
        ],
      ),
    );
  }
}

/// El comercio o, en un traslado, qué es: las dos cuentas ya van abajo.
String _nameOf(Transaction t) => t.needsReview
    ? 'Posible traslado'
    : t.kind == TransactionKind.transfer
    ? 'Traslado'
    : t.title;

/// Dónde, cuánto y cuándo. Debajo, si no es la primera vez, las demás.
class _Header extends ConsumerWidget {
  const _Header({required this.t, required this.history});

  final Transaction t;
  final MerchantHistory? history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = history;
    final income = t.kind == TransactionKind.income;
    final expense = t.kind == TransactionKind.expense;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: t.kind.label,
          child: Figure(
            label: _nameOf(t),
            value: expense ? -t.amount : t.amount,
            signed: income,
            caption: whenLabel(t.date, ref.watch(nowProvider)),
          ),
        ),
        if (h == null)
          const SizedBox(height: AppSpace.lg)
        else ...[
          const SizedBox(height: AppSpace.xs),
          MerchantBars(history: h),
        ],
      ],
    );
  }
}

/// La cuenta de donde salió (o a donde llegó). Tocarla la abre.
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.verb,
    required this.account,
    required this.known,
  });

  /// "Pagaste con", "Llegó a".
  final String verb;
  final Account? account;

  /// Ya llegaron las cuentas: si no está, es que ya no está en Inti.
  final bool known;

  @override
  Widget build(BuildContext context) {
    final a = account;
    if (a == null) {
      return RowTile(
        leading: const LeadingIcon(AppIcons.wallet),
        title: known
            ? '$verb una cuenta que ya no está en Inti'
            : '$verb una de tus cuentas',
        subtitle: known ? null : 'Todavía no sabemos cuál',
      );
    }
    return RowTile(
      leading: AccountBadge(a),
      title: '$verb ${a.shortName}',
      subtitle: a.secondaryLine,
      semanticLabel: '$verb ${a.spokenName}. ${a.spokenLine}',
      onTap: () => context.push(Routes.account(a.id)),
    );
  }
}
