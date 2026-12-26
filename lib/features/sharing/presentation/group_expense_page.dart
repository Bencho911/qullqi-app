import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/ask_sheet.dart';
import 'package:inti/features/sharing/presentation/widgets/share_rows.dart';

/// En qué se suele ir la plata de un grupo, para no escribirlo.
const _ideas = <GroupKind, List<String>>{
  GroupKind.home: ['Mercado', 'Arriendo', 'Servicios', 'Internet', 'Aseo'],
  GroupKind.trip: ['Hotel', 'Gasolina', 'Peajes', 'Comida', 'Tiquetes'],
  GroupKind.event: ['Comida', 'Bebidas', 'Entradas', 'Taxi', 'Regalo'],
};

/// Un gasto del grupo: cuánto fue, quién pagó y cuánto le toca a cada persona,
/// que se ve mientras se escribe.
class AddSharedExpensePage extends ConsumerStatefulWidget {
  const AddSharedExpensePage({required this.groupId, super.key});

  final String groupId;

  @override
  ConsumerState<AddSharedExpensePage> createState() =>
      _AddSharedExpensePageState();
}

class _AddSharedExpensePageState extends ConsumerState<AddSharedExpensePage>
    with BusyAction<AddSharedExpensePage> {
  String _digits = '';
  String _title = '';
  String _paidBy = meId;

  /// Quienes no entran en este gasto.
  final Set<String> _out = {};

  /// Lo que le toca a alguien si no es una parte igual a las demás.
  final Map<String, int> _fixed = {};
  final _request = RequestKey();
  bool _tried = false;

  int get _amount => AmountInput.value(_digits);

  ExpenseSplit _split(SharedGroup g) => ExpenseSplit.of(
    amount: _amount,
    // En el orden del grupo, para que el reparto sea estable.
    people: [
      for (final m in g.members)
        if (!_out.contains(m.id)) m.id,
    ],
    fixed: _fixed,
  );

  Future<void> _save(SharedGroup g) async {
    setState(() => _tried = true);
    final split = _split(g);
    if (_amount <= 0 ||
        _title.isEmpty ||
        split.shares.isEmpty ||
        !split.exact) {
      return revealErrors(context);
    }
    final ok = await runBusy(
      () => ref
          .read(groupsRepositoryProvider)
          .addExpense(
            groupId: g.id,
            title: _title,
            amount: _amount,
            paidBy: _paidBy,
            participants: split.shares.keys.toList(),
            shares: split.shares,
            requestId: _request.of((
              g.id,
              _title,
              _amount,
              _paidBy,
              '${split.shares}',
            )),
          ),
      failed: 'No pudimos guardar el gasto. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(context, 'Anotamos $_title en ${g.name}');
    context.finish();
  }

  Future<void> _askTitle(SharedGroup g) => askInSheet(
    context,
    title: '¿Qué fue?',
    label: 'Nombre del gasto',
    hint: 'Ej. mercado del mes',
    value: _title,
    done: 'Usar este nombre',
    suggestions: _ideas[g.kind]!,
    onChanged: (v) => setState(() => _title = v),
  );

  void _askShare(Person p, int current) => unawaited(
    askShare(
      context,
      person: p,
      current: current,
      fixed: _fixed[p.id],
      onChanged: (v) => setState(() {
        v == null ? _fixed.remove(p.id) : _fixed[p.id] = v;
      }),
    ),
  );

  void _toggle(String id, {required bool on}) => setState(() {
    if (on) {
      _out.remove(id);
    } else {
      _out.add(id);
      _fixed.remove(id);
    }
  });

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(groupsProvider);
    final g = groups.value?.where((x) => x.id == widget.groupId).firstOrNull;
    if (g == null) return _missing(groups);

    final split = _split(g);
    return DiscardGuard(
      dirty:
          _amount > 0 ||
          _title.isNotEmpty ||
          _paidBy != meId ||
          _out.isNotEmpty ||
          _fixed.isNotEmpty,
      busy: busy,
      title: '¿Descartar este gasto?',
      confirmLabel: 'Descartar gasto',
      child: KeypadPage(
        title: 'Gasto en ${g.name}',
        amount: AmountDisplay(
          label: '¿Cuánto fue?',
          digits: _digits,
          error: _tried && _amount <= 0 ? 'Escribe cuánto fue.' : null,
        ),
        fields: [
          PickField(
            label: '¿Qué fue?',
            value: _title.isEmpty ? 'Escribe o elige' : _title,
            placeholder: _title.isEmpty,
            semanticValue: _title.isEmpty ? 'Falta' : null,
            error: _tried && _title.isEmpty
                ? 'Escribe qué fue el gasto.'
                : null,
            onTap: () => unawaited(_askTitle(g)),
          ),
          const SizedBox(height: AppSpace.xs),
          const FieldLabel('¿Quién pagó?'),
          ChoiceChips<String>(
            label: '¿Quién pagó?',
            scroll: true,
            options: [for (final m in g.members) Choice(m.id, m.label)],
            selected: _paidBy,
            onSelected: (id) => setState(() => _paidBy = id),
          ),
          const SizedBox(height: AppSpace.sm),
          const FieldLabel('¿Entre quiénes se reparte?', spoken: true),
          for (final m in g.members)
            ShareRow(
              person: m,
              share: split.shares[m.id],
              fixed: _fixed.containsKey(m.id),
              total: _amount,
              onToggle: (on) => _toggle(m.id, on: on),
              onEdit: () => _askShare(m, split.shares[m.id] ?? 0),
            ),
          Padding(
            padding: AppSpace.side,
            child: SplitMessage(
              split: split,
              amount: _amount,
              tried: _tried,
              touched: _fixed.isNotEmpty,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        keypad: AmountKeypad(
          digits: _digits,
          onChanged: (d) => setState(() => _digits = d),
        ),
        action: AppButton(
          label: 'Guardar gasto',
          loading: busy,
          loadingLabel: 'Guardando…',
          onPressed: () => _save(g),
        ),
      ),
    );
  }

  /// Sin el grupo no hay entre quiénes repartir: carga, falla o ya no existe.
  Widget _missing(AsyncValue<List<SharedGroup>> groups) => AppPage(
    title: 'Agregar gasto',
    modal: true,
    showTitle: false,
    children: [
      switch (groups) {
        AsyncValue(hasValue: true) => StateView(
          mood: StateMood.nothing,
          title: 'Este grupo ya no existe',
          message: 'Puede que lo hayas eliminado.',
          actionLabel: 'Ver tus grupos',
          onAction: () => context.pushReplacement(Routes.groups),
        ),
        AsyncError() => LoadError(
          what: 'este grupo',
          onRetry: () => ref.invalidate(groupsProvider),
        ),
        _ => const LoadingRows(what: 'este grupo', count: 3),
      },
    ],
  );
}
