import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/rules/presentation/rules_page.dart';
import 'package:inti/features/transactions/data/ledger.dart';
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

  /// Un enlace dañado puede traer una categoría que no existe: se elige aquí.
  late final String? _given = Categories.canPick(widget.categoryId)
      ? widget.categoryId
      : null;
  late String? _categoryId = _given;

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

  /// Qué cambia en lo que ya hay si esta regla se suma a las otras.
  RuleChange _changes(CategoryRule rule, Merchants merchants) => changeOf(
    rule,
    merchants,
    rules: withRule(ref.read(categoryRulesProvider), rule, instead: _editing),
  );

  Future<void> _save(Merchants? merchants) async {
    setState(() => _tried = true);
    final rule = _rule;
    if (rule == null) {
      revealErrors(context);
      return;
    }
    final lasting = lastingContext(context);
    final notifier = ref.read(categoryRulesProvider.notifier);
    final ledger = ref.read(ledgerProvider);
    final before = ref.read(categoryRulesProvider);
    final affected = _applyToPast && merchants != null
        ? _changes(rule, merchants).affected
        : const <Transaction>[];
    final ok = await runBusy(() async {
      // Primero lo que puede fallar, en un solo envío: si no sale, no queda ni
      // la regla ni la mitad de los movimientos.
      await ledger.editAll([
        for (final t in affected) t.id,
      ], (t) => t.copyWith(categoryId: rule.categoryId));
      await notifier.add(
        keyword: rule.keyword,
        categoryId: rule.categoryId,
        instead: _editing,
      );
    }, failed: 'No pudimos guardar la regla. Intenta de nuevo.');
    if (!ok || !mounted) return;
    final after = ref.read(categoryRulesProvider);
    context.finish();
    if (!lasting.mounted) return;
    final what = _editing == null ? 'Creamos' : 'Cambiamos';
    final was = {for (final t in affected) t.id: t.categoryId};
    showUndo(
      lasting,
      affected.isEmpty
          ? '$what la regla de ${rule.keyword}'
          : '$what la regla y clasificamos ${movementsLabel(affected.length)}',
      undo: () async {
        // Sobre lo que haya ahora: solo vuelve la categoría, y no la de los que
        // se movieron a mano después.
        await ledger.editAll(
          was.keys,
          (t) => t.categoryId == rule.categoryId
              ? t.copyWith(categoryId: was[t.id])
              : t,
        );
        await notifier.undo(before: before, after: after);
      },
      undone: affected.isEmpty
          ? 'Tus reglas quedaron como estaban'
          : 'Tus reglas y tus movimientos quedaron como estaban',
      failed: 'No pudimos deshacerlo. Revisa tus movimientos.',
    );
  }

  void _delete(CategoryRule rule) {
    final lasting = lastingContext(context);
    final notifier = ref.read(categoryRulesProvider.notifier);
    final before = ref.read(categoryRulesProvider);
    unawaited(notifier.remove(rule.id));
    final after = ref.read(categoryRulesProvider);
    // Sin pasar por "¿Descartar?": ya se decidió.
    context.finish();
    if (!lasting.mounted) return;
    showUndo(
      lasting,
      'Eliminamos la regla de ${rule.keyword}',
      undo: () => notifier.undo(before: before, after: after),
      undone: 'La regla de ${rule.keyword} sigue activa',
    );
  }

  /// "Rappi pedido", "Rappi pedido y Rappi Turbo" o "Rappi pedido, Rappi Turbo
  /// y 3 más".
  static String _some(List<String> names) => switch (names) {
    [final a] => a,
    [final a, final b] => '$a y $b',
    [final a, final b, ...final rest] => '$a, $b y ${rest.length} más',
    _ => '',
  };

  /// Qué va a cambiar entre lo que ya hay.
  String _past(AsyncValue<Merchants> merchants) {
    if (!merchants.hasValue) {
      return merchants.hasError
          ? 'No pudimos revisar tus movimientos. La regla vale para los nuevos.'
          : 'Buscando movimientos…';
    }
    final rule = _rule;
    if (rule == null) {
      return 'Escribe el comercio y elige la categoría para ver cuántos son.';
    }
    final RuleChange(:affected, :ruledByOther) = _changes(
      rule,
      merchants.requireValue,
    );
    final keep = switch (ruledByOther) {
      [] => '',
      [final one] => '$one tiene su propia regla y sigue igual.',
      _ => '${_some(ruledByOther)} tienen su propia regla y siguen igual.',
    };
    if (affected.isEmpty) {
      return keep.isEmpty ? 'No hay movimientos por cambiar.' : keep;
    }
    final names = {for (final t in affected) t.title}.toList();
    final changes =
        'Cambia ${movementsLabel(affected.length)} de ${_some(names)}.';
    return keep.isEmpty ? changes : '$changes $keep';
  }

  @override
  Widget build(BuildContext context) {
    final merchants = ref.watch(merchantsProvider);
    ref.watch(categoryRulesProvider);
    final editing = _editing;
    return DiscardGuard(
      dirty:
          _keyword.text.trim() != (widget.keyword ?? '') ||
          _categoryId != _given ||
          !_applyToPast,
      busy: busy,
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
            onPressed: () => _save(merchants.value),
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
            label: 'Van a',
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
            subtitle: _past(merchants),
            value: _applyToPast && merchants.hasValue,
            onChanged: merchants.hasValue
                ? (v) => setState(() => _applyToPast = v)
                : null,
          ),
        ],
      ),
    );
  }
}
