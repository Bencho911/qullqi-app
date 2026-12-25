import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/rules/presentation/rules_page.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

/// Crear o cambiar una regla: el comercio, la categoría y si también vale para
/// lo que ya hay.
///
/// Si ya existe una regla con ese comercio, se cambia esa en vez de crear otra.
class RuleEditorPage extends ConsumerStatefulWidget {
  const RuleEditorPage({super.key, this.keyword, this.categoryId});

  /// Comercio y categoría de partida.
  final String? keyword;
  final String? categoryId;

  @override
  ConsumerState<RuleEditorPage> createState() => _RuleEditorPageState();
}

class _RuleEditorPageState extends ConsumerState<RuleEditorPage>
    with BusyAction<RuleEditorPage> {
  late final _keyword = TextEditingController(text: widget.keyword ?? '');
  late String? _categoryId = widget.categoryId;

  /// La regla que se está cambiando, si ya había una.
  late final CategoryRule? _editing = ref
      .read(categoryRulesProvider)
      .where((r) => r.id == normalizeForSearch(widget.keyword ?? ''))
      .firstOrNull;
  bool _applyToPast = true;
  bool _tried = false;

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  bool get _keywordMissing => _keyword.text.trim().length < 2;

  CategoryRule? get _rule => _keywordMissing || _categoryId == null
      ? null
      : CategoryRule(keyword: _keyword.text.trim(), categoryId: _categoryId!);

  Future<void> _save(List<Transaction> all) async {
    setState(() => _tried = true);
    final rule = _rule;
    if (rule == null) {
      revealErrors(context);
      return;
    }
    final notifier = ref.read(categoryRulesProvider.notifier);
    final repo = ref.read(transactionsRepositoryProvider);
    final before = ref.read(categoryRulesProvider);
    final affected = _applyToPast
        ? affectedBy(rule, all)
        : const <Transaction>[];
    final root = Navigator.of(context, rootNavigator: true);
    final ok = await runBusy(() async {
      final old = _editing;
      if (old != null && old.id != rule.id) await notifier.remove(old.id);
      await notifier.add(keyword: rule.keyword, categoryId: rule.categoryId);
      // Si falla a mitad de camino, reintentar sigue con los que faltan.
      for (final t in affected) {
        await repo.update(t.copyWith(categoryId: rule.categoryId));
      }
    }, failed: 'No pudimos terminar de aplicar la regla. Intenta de nuevo.');
    if (!ok || !mounted) return;
    final what = _editing == null ? 'Creamos' : 'Cambiamos';
    showToast(
      context,
      affected.isEmpty
          ? '$what la regla de ${rule.keyword}'
          : '$what la regla y clasificamos ${movementsLabel(affected.length)}',
      actionLabel: 'Deshacer',
      onAction: () => unawaited(
        runOrExplain(root.context, () async {
          await notifier.restore(before);
          for (final t in affected) {
            await repo.update(t);
          }
        }, failed: 'No pudimos deshacerlo todo. Revisa tus movimientos.'),
      ),
    );
    context.pop();
  }

  void _delete(CategoryRule rule) {
    final notifier = ref.read(categoryRulesProvider.notifier);
    final before = ref.read(categoryRulesProvider);
    unawaited(notifier.remove(rule.id));
    showToast(
      context,
      'Eliminamos la regla de ${rule.keyword}',
      actionLabel: 'Deshacer',
      onAction: () => unawaited(notifier.restore(before)),
    );
    // Sin pasar por "¿Descartar?": ya se decidió.
    context.pop();
  }

  /// Qué va a cambiar entre lo que ya hay.
  String _past(AsyncValue<List<Transaction>> txs) {
    if (!txs.hasValue) {
      return txs.hasError
          ? 'No pudimos revisar tus movimientos. La regla vale para los nuevos.'
          : 'Buscando movimientos…';
    }
    final rule = _rule;
    if (rule == null) {
      return 'Escribe el comercio y elige la categoría para ver cuántos son.';
    }
    final affected = affectedBy(rule, txs.requireValue);
    if (affected.isEmpty) return 'No hay movimientos por cambiar.';
    final names = {for (final t in affected) t.title}.toList();
    final shown = names.take(2).join(' y ');
    return 'Cambia ${movementsLabel(affected.length)} de $shown'
        '${names.length > 2 ? ' y ${names.length - 2} más' : ''}.';
  }

  @override
  Widget build(BuildContext context) {
    final txs = ref.watch(transactionsProvider);
    final editing = _editing;
    return DiscardGuard(
      dirty:
          !busy &&
          (_keyword.text.trim() != (widget.keyword ?? '') ||
              _categoryId != widget.categoryId ||
              !_applyToPast),
      title: editing == null
          ? '¿Descartar esta regla?'
          : '¿Descartar los cambios?',
      confirmLabel: editing == null ? 'Descartar regla' : 'Descartar cambios',
      child: AppPage(
        title: editing == null ? 'Regla nueva' : 'Cambiar regla',
        modal: true,
        actions: [
          if (editing != null)
            CircleButton(
              icon: AppIcons.delete,
              tooltip: 'Eliminar regla',
              onTap: () => _delete(editing),
            ),
        ],
        footer: ActionBar(
          primary: AppButton(
            label: editing == null ? 'Crear regla' : 'Guardar regla',
            loading: busy,
            loadingLabel: 'Guardando…',
            onPressed: () => _save(txs.value ?? const []),
          ),
        ),
        children: [
          AppField(
            label: 'Los movimientos de',
            hint: 'Ej. Rappi',
            help: 'Basta una parte del nombre, con o sin tildes.',
            controller: _keyword,
            autofocus: widget.keyword == null,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            error: _tried && _keywordMissing
                ? 'Escribe al menos 2 letras del comercio.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
          const FieldLabel('Van a'),
          ChoiceChips<String>(
            label: 'Categoría',
            options: [
              for (final c in Categories.pickable)
                Choice(c.id, c.name, icon: c.icon),
            ],
            selected: _categoryId,
            onSelected: (id) => setState(() => _categoryId = id),
          ),
          Padding(
            padding: AppSpace.side,
            child: FieldMessage(
              error: _tried && _categoryId == null
                  ? 'Elige una categoría.'
                  : null,
            ),
          ),
          const SizedBox(height: AppSpace.md),
          SwitchTile(
            title: 'Cambiar también los que ya tienes',
            subtitle: _past(txs),
            value: _applyToPast && txs.hasValue,
            onChanged: txs.hasValue
                ? (v) => setState(() => _applyToPast = v)
                : null,
          ),
        ],
      ),
    );
  }
}
