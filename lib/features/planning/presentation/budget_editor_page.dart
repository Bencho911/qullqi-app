import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/planning_controller.dart';
import 'package:inti/features/planning/presentation/widgets/plan_header.dart';
import 'package:inti/features/planning/presentation/widgets/plan_state_page.dart';
import 'package:inti/features/transactions/data/known_days_provider.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Editor con una categoría ya puesta y su tope sugerido.
String newBudgetFor(String categoryId, Ownership ownership) =>
    '${Routes.budgetEditor}?categoria=$categoryId&de=${ownership.name}';

/// Lo que se suele gastar en una categoría, para comparar con el tope.
String habitNote(SpendingHabit h, DateTime now) {
  if (h.typical != null) {
    // Es un promedio: con el peso exacto parecería más preciso de lo que es.
    final rounded = math.max(1, (h.typical! / 1000).round()) * 1000;
    return 'Sueles gastar unos ${Cop.format(rounded)} al mes';
  }
  if (h.lastMonth > 0) {
    return 'El mes pasado gastaste ${Cop.format(h.lastMonth)}';
  }
  if (h.thisMonth > 0) return _soFar(h, now);
  return 'Aún no vemos gastos en esta categoría';
}

String _soFar(SpendingHabit h, DateTime now) =>
    'En ${Dates.month(now)} llevas ${Cop.format(h.thisMonth)}';

/// Crear un presupuesto o cambiar su tope.
class BudgetEditorPage extends ConsumerStatefulWidget {
  const BudgetEditorPage({super.key, this.editId});

  /// Si viene, se cambia el tope de ese presupuesto.
  final String? editId;

  @override
  ConsumerState<BudgetEditorPage> createState() => _BudgetEditorPageState();
}

class _BudgetEditorPageState extends ConsumerState<BudgetEditorPage>
    with BusyAction<BudgetEditorPage> {
  final _request = RequestKey();
  String? _categoryId;
  Ownership _ownership = Ownership.personal;
  int? _amount;

  /// Cómo empezó, para saber si hay algo que perder al cerrar.
  (String?, Ownership, int?) _initial = (null, Ownership.personal, null);
  bool _ready = false;
  bool _tried = false;

  /// Cambia para que el campo tome un monto que no se escribió.
  int _fill = 0;

  bool get _isNew => widget.editId == null;

  void _start(
    Budget? editing,
    List<Budget> budgets,
    List<Transaction> txs,
    DateTime now,
  ) {
    _ready = true;
    if (editing != null) {
      _categoryId = editing.categoryId;
      _ownership = editing.ownership;
      _amount = editing.limit;
    } else {
      final from = GoRouterState.of(context).uri.queryParameters;
      final business =
          from['de'] == Ownership.business.name ||
          (from['de'] == null && ref.read(scopeProvider) == Scope.business);
      _ownership = business ? Ownership.business : Ownership.personal;
      // Un enlace viejo puede traer una que ya tiene presupuesto.
      _categoryId = _free(
        budgets,
        _ownership,
      ).where((c) => c.id == from['categoria']).firstOrNull?.id;
      if (_categoryId != null) {
        _amount = SpendingHabit.of(
          _categoryId!,
          _ownership,
          txs,
          now,
          known: ref.read(knownDaysProvider),
        ).suggestedLimit;
      }
    }
    _initial = (_categoryId, _ownership, _amount);
  }

  Future<void> _save(Budget? editing) async {
    setState(() => _tried = true);
    if (_categoryId == null || (_amount ?? 0) <= 0) {
      revealErrors(context);
      return;
    }
    final name = Categories.byId(_categoryId!).name;
    final limit = '${Cop.format(_amount!)} al mes';
    final ok = await runBusy(
      () => ref
          .read(plansRepositoryProvider)
          .saveBudget(
            id: editing?.id,
            categoryId: _categoryId!,
            limit: _amount!,
            ownership: _ownership,
            requestId: _request.of((
              editing?.id,
              _categoryId,
              _amount,
              _ownership,
            )),
          ),
      failed:
          'No pudimos ${_isNew ? 'crear el presupuesto' : 'guardar el tope'} '
          'de $name. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(
      context,
      _isNew
          ? 'Creamos el presupuesto de $name: $limit'
          : 'El tope de $name ahora es $limit',
    );
    context.finish();
  }

  @override
  Widget build(BuildContext context) {
    final budgets = ref.watch(budgetsProvider);
    // Sin los movimientos se puede poner el tope igual; solo falta la ayuda.
    final txs = ref.watch(transactionsProvider);
    final now = ref.watch(nowProvider);
    final editing = budgets.value
        ?.where((b) => b.id == widget.editId)
        .firstOrNull;
    final gone = !_isNew && budgets.hasValue && editing == null;
    final known = txs.hasValue || txs.hasError;
    if (!_ready && budgets.hasValue && !gone && known) {
      _start(editing, budgets.requireValue, txs.value ?? const [], now);
    }
    if (!_ready) {
      final title = _isNew ? 'Presupuesto nuevo' : 'Cambiar el tope';
      if (gone || budgets.failed) {
        return PlanStatePage(
          title: title,
          modal: true,
          value: budgets,
          what: 'tus presupuestos',
          onRetry: () => ref.invalidate(budgetsProvider),
          gone: const BudgetGone(),
        );
      }
      return AppPage(
        title: title,
        modal: true,
        children: [
          Semantics(
            label: 'Cargando',
            liveRegion: true,
            child: SkeletonRows(
              count: 3,
              onRetry: () => retryAll(ref, budgetSources),
            ),
          ),
        ],
      );
    }

    final category = _categoryId == null ? null : Categories.byId(_categoryId!);
    final habit = _categoryId == null || !txs.hasValue
        ? null
        : SpendingHabit.of(
            _categoryId!,
            _ownership,
            txs.value!,
            now,
            known: ref.watch(knownDaysProvider),
          );
    // La elegida se queda: si se guardó sin que llegara la respuesta, ya tiene
    // tope.
    final choices = [
      for (final c in _free(
        budgets.value ?? const [],
        _ownership,
        keep: _categoryId,
      ))
        Choice(c.id, c.name, icon: c.icon),
    ];
    final suggested = habit?.suggestedLimit;

    return DiscardGuard(
      dirty: (_categoryId, _ownership, _amount) != _initial,
      busy: busy,
      title: _isNew
          ? '¿Descartar este presupuesto?'
          : '¿Descartar el tope nuevo?',
      confirmLabel: _isNew ? 'Descartar presupuesto' : 'Descartar cambio',
      child: AppPage(
        title: _isNew ? 'Presupuesto nuevo' : 'Tope de ${category!.name}',
        modal: true,
        footer: ActionBar(
          note: _consequence(habit, now),
          primary: AppButton(
            label: _isNew ? 'Crear presupuesto' : 'Guardar tope',
            loading: busy,
            loadingLabel: _isNew ? 'Creando…' : 'Guardando…',
            onPressed: () => _save(editing),
          ),
        ),
        children: [
          // De ahí sale cuánto se suele gastar.
          FreshnessNotice(budgetSources),
          if (_isNew) ...[
            OwnershipField(
              value: _ownership,
              onChanged: (o) => setState(() {
                _ownership = o;
                // La categoría puede tener ya un tope en la otra parte.
                _categoryId = null;
              }),
            ),
            const SizedBox(height: AppSpace.lg),
            const FieldLabel('¿En qué categoría?'),
            if (choices.isEmpty)
              const SectionNote(
                'Ya les pusiste tope a todas. Puedes cambiarlo desde cada '
                'presupuesto.',
              )
            else
              ChoiceChips<String>(
                label: '¿En qué categoría?',
                options: choices,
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
            const SizedBox(height: AppSpace.lg),
          ],
          MoneyField(
            key: ValueKey(_fill),
            label: '¿Cuánto quieres gastar al mes, máximo?',
            initial: _amount,
            autofocus: !_isNew,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => unawaited(_save(editing)),
            onChanged: (v) => setState(() => _amount = v),
            help: habit == null ? null : _help(habit, now),
            error: _tried && (_amount ?? 0) <= 0
                ? 'Escribe el tope del mes.'
                : null,
          ),
          if (suggested != null && suggested != _amount)
            Padding(
              padding: AppSpace.side.copyWith(top: AppSpace.xxs),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppChip(
                  label: 'Usar ${Cop.format(suggested)}',
                  icon: AppIcons.simulate,
                  onTap: () {
                    Haptics.select();
                    setState(() {
                      _amount = suggested;
                      _fill++;
                    });
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Las categorías que aún no tienen tope, para no repetir ninguna, y [keep].
  static Iterable<Category> _free(
    List<Budget> budgets,
    Ownership o, {
    String? keep,
  }) => Categories.pickable.where(
    (c) =>
        c.id == keep ||
        !budgets.any((b) => b.categoryId == c.id && b.ownership == o),
  );

  static String _help(SpendingHabit h, DateTime now) =>
      (h.typical != null || h.lastMonth > 0) && h.thisMonth > 0
      ? '${habitNote(h, now)}. ${_soFar(h, now)}.'
      : '${habitNote(h, now)}.';

  /// Qué pasa este mes con ese tope, antes de guardarlo.
  Widget? _consequence(SpendingHabit? habit, DateTime now) {
    final amount = _amount ?? 0;
    if (habit == null || habit.thisMonth == 0 || amount == 0) return null;
    final left = amount - habit.thisMonth;
    final month = Dates.month(now);
    return PlanNote(
      left < 0
          ? 'Con ese tope ya te pasaste ${Cop.format(-left)} en $month.'
          : left == 0
          ? 'Con ese tope no te queda nada para $month.'
          : 'Con ese tope te quedan ${Cop.format(left)} para lo que falta de '
                '$month.',
    );
  }
}

/// El presupuesto se eliminó (quizá en otro teléfono).
class BudgetGone extends StatelessWidget {
  const BudgetGone({super.key});

  @override
  Widget build(BuildContext context) => StateView(
    mood: StateMood.nothing,
    title: 'Este presupuesto ya no existe',
    message: 'Tus gastos siguen igual en Movimientos.',
    actionLabel: 'Ver tus presupuestos',
    onAction: () => context.go(Routes.budgets),
  );
}
