import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/anomalies/data/anomalies_provider.dart';
import 'package:inti/features/anomalies/presentation/anomaly_notice.dart';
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
import 'package:inti/features/transactions/presentation/widgets/from_to.dart';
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
      _ => AppPage.sky(
        title: 'Movimiento',
        header: const SizedBox.shrink(),
        children: [
          AsyncView(
            value: tx,
            what: 'el movimiento',
            onRetry: () => ref.invalidate(transactionsProvider),
            builder: (_) => const SizedBox.shrink(),
          ),
        ],
      ),
    };
  }
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail({required this.t});

  final Transaction t;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> with BusyAction {
  late final TextEditingController _note = TextEditingController(
    text: widget.t.note ?? '',
  );

  /// Lo que se acaba de elegir, mientras se guarda: el selector responde al
  /// toque, no al servidor.
  Ownership? _ownership;

  /// Qué se respondió sobre el traslado, mientras se guarda.
  bool? _answer;

  Transaction get _t => widget.t;

  bool get _noteChanged => _note.text.trim() != (_t.note ?? '');

  @override
  void didUpdateWidget(_Detail old) {
    super.didUpdateWidget(old);
    // Al deshacer, la nota vuelve a la de antes.
    final before = old.t.note ?? '';
    if (before != (_t.note ?? '') && _note.text.trim() == before) {
      _note.text = _t.note ?? '';
    }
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
    final repo = ref.read(transactionsRepositoryProvider);
    final rules = ref.read(categoryRulesProvider.notifier);
    final name = Categories.byId(choice.id).name;
    final rule = CategoryRule(keyword: t.title, categoryId: choice.id);
    // La que hubiera para este comercio, por si se deshace.
    final replaced = ref
        .read(categoryRulesProvider)
        .where((r) => r.id == rule.id)
        .firstOrNull;
    await changeAndTell(
      lastingContext(context),
      () async {
        await repo.update(t.copyWith(categoryId: choice.id));
        if (choice.always) {
          await rules.add(keyword: rule.keyword, categoryId: rule.categoryId);
        }
      },
      done: choice.always ? 'Desde ahora, siempre en $name' : 'Quedó en $name',
      undo: () async {
        await repo.update(t);
        if (!choice.always) return;
        await (replaced == null
            ? rules.remove(rule.id)
            : rules.add(
                keyword: replaced.keyword,
                categoryId: replaced.categoryId,
              ));
      },
    );
  }

  Future<void> _changeOwnership(Ownership o) async {
    setState(() => _ownership = o);
    await saveTransaction(
      context,
      ref,
      _t.copyWith(ownership: o),
      done: 'Ahora cuenta en ${o.label}',
      undo: _t,
    );
    if (mounted) setState(() => _ownership = null);
  }

  Future<void> _resolve({required bool isTransfer}) async {
    setState(() => _answer = isTransfer);
    final counts = _t.kind == TransactionKind.income ? 'ingreso' : 'gasto';
    await saveTransaction(
      context,
      ref,
      resolveTransfer(_t, isTransfer: isTransfer),
      done: isTransfer ? 'Ya no cuenta como $counts' : 'Cuenta como $counts',
      undo: _t,
    );
    if (mounted) setState(() => _answer = null);
  }

  Future<void> _saveNote() async {
    FocusScope.of(context).unfocus();
    final note = _note.text.trim();
    final ok = await runBusy(
      () => ref
          .read(transactionsRepositoryProvider)
          .update(_t.copyWith(note: note)),
      failed: 'No pudimos guardar la nota. Sigue escrita aquí.',
    );
    if (!ok || !mounted) return;
    showToast(context, note.isEmpty ? 'Quitamos la nota' : 'Guardamos la nota');
  }

  void _delete() {
    final t = _t;
    final ledger = ref.read(ledgerProvider);
    final lasting = lastingContext(context);
    context.pop();
    unawaited(
      changeAndTell(
        lasting,
        () => ledger.remove(t),
        done: 'Eliminamos ${t.title}',
        undo: () => ledger.restore(t),
        failed: 'No pudimos eliminar ${t.title}. Sigue en tus movimientos.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final account = accounts.where((a) => a.id == t.accountId).firstOrNull;
    final anomaly = (ref.watch(anomaliesProvider).value ?? const [])
        .where((a) => a.transaction.id == t.id)
        .firstOrNull;
    final history = ref.watch(_historyProvider(t.id));
    final transfer = t.kind == TransactionKind.transfer;
    return DiscardGuard(
      dirty: _noteChanged && !busy,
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
                income: t.kind == TransactionKind.income,
                saving: _answer,
                locked: _answer != null,
                onAnswer: ({required isTransfer}) =>
                    unawaited(_resolve(isTransfer: isTransfer)),
              )
            : null,
        children: [
          if (history != null) MerchantGround(history: history),
          if (anomaly != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: AnomalyNotice(
                anomaly: anomaly,
                institution: account?.institution,
              ),
            ),
          if (t.needsReview)
            TransferQuestion(transaction: t, accounts: accounts)
          else if (transfer)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.lg),
              child: TransferRoute(transaction: t, accounts: accounts),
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
            ),
          ],
          const SizedBox(height: AppSpace.md),
          OwnershipField(
            value: _ownership ?? t.ownership,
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
          if (!t.needsReview)
            RowGroup(
              children: [
                if (transfer)
                  RowTile(
                    leading: const LeadingIcon(AppIcons.expense),
                    title: 'No fue un traslado',
                    subtitle: 'Vuelve a contar como gasto',
                    showChevron: false,
                    onTap: () => _resolve(isTransfer: false),
                  )
                else ...[
                  RowTile(
                    leading: const LeadingIcon(AppIcons.transfer),
                    title: 'Fue un traslado entre tus cuentas',
                    subtitle: t.kind == TransactionKind.income
                        ? 'Deja de contar como ingreso'
                        : 'Deja de contar como gasto',
                    showChevron: false,
                    onTap: () => _resolve(isTransfer: true),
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
class _Header extends StatelessWidget {
  const _Header({required this.t, required this.history});

  final Transaction t;
  final MerchantHistory? history;

  @override
  Widget build(BuildContext context) {
    final h = history;
    final income = t.kind == TransactionKind.income;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: t.kind.label,
          child: Figure(
            label: _nameOf(t),
            value: t.kind == TransactionKind.expense ? -t.amount : t.amount,
            signed: income,
            caption: whenLabel(t.date),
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
  const _AccountRow({required this.verb, required this.account});

  /// "Pagaste con", "Llegó a".
  final String verb;
  final Account? account;

  @override
  Widget build(BuildContext context) {
    final a = account;
    if (a == null) {
      return RowTile(
        leading: const LeadingIcon(AppIcons.wallet),
        title: '$verb una cuenta que ya no está en Inti',
      );
    }
    return RowTile(
      leading: AccountBadge(a),
      title: keepEnding('$verb ${a.shortName}'),
      subtitle: a.secondaryLine,
      semanticLabel: sayEnding('$verb ${a.shortName}. ${a.secondaryLine}'),
      onTap: () => context.push(Routes.account(a.id)),
    );
  }
}
