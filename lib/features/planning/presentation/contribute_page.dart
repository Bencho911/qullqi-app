import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/goal_detail_page.dart';
import 'package:inti/features/planning/presentation/widgets/goal_celebration.dart';
import 'package:inti/features/planning/presentation/widgets/plan_state_page.dart';

/// Separar plata para una meta. No mueve nada: solo lo anota.
class ContributePage extends ConsumerStatefulWidget {
  const ContributePage({required this.goalId, super.key});

  final String goalId;

  @override
  ConsumerState<ContributePage> createState() => _ContributePageState();
}

class _ContributePageState extends ConsumerState<ContributePage>
    with BusyAction<ContributePage> {
  String _digits = '';
  bool _tried = false;

  final _request = RequestKey();

  /// El primer intento de separar este monto y la meta como estaba antes. Si se
  /// anotó y se perdió la respuesta, la meta ya viene con el aporte: al
  /// reintentar no se cuenta dos veces ni se celebra lo que no es.
  ({String id, Goal before})? _attempt;

  /// La meta antes y después, si esto la completó.
  ({Goal before, Goal after, VoidCallback onLeave})? _completed;

  /// La meta como estaba al guardar: mientras la pantalla se va, "te faltan"
  /// no cambia bajo lo que se acaba de escribir.
  Goal? _sent;

  int get _amount => AmountInput.value(_digits);

  Future<void> _save(Goal g) async {
    setState(() => _tried = true);
    final amount = _amount;
    if (amount <= 0) {
      revealErrors(context);
      return;
    }
    final now = ref.read(clockProvider)();
    final id = _request.of((g.id, amount));
    if (_attempt?.id != id) _attempt = (id: id, before: g);
    final before = _attempt!.before;
    _sent = before;
    final plans = ref.read(plansRepositoryProvider);
    final ok = await runBusy(
      () => plans.contribute(g.id, amount, requestId: id),
      failed: 'No pudimos anotarlo. Lo que escribiste sigue aquí.',
    );
    if (!ok) _sent = null;
    if (!ok || !mounted) return;
    final after = before.withContribution(
      Contribution(amount: amount, date: now),
    );
    // Un cero de más se nota al ver la meta: ahí mismo se deshace.
    void tell() {
      final money = Cop.format(amount);
      showUndo(
        context,
        'Separaste $money para ${g.name}',
        undo: () => plans.undoContribution(g.id, requestId: id),
        undone: '${g.name} quedó como estaba',
        failed:
            'No pudimos deshacerlo. Siguen separados $money para ${g.name}.',
      );
    }

    if (after.done && !before.done) {
      setState(
        () => _completed = (before: before, after: after, onLeave: tell),
      );
      return;
    }
    tell();
    context.finish();
  }

  void _use(int amount) {
    Haptics.select();
    setState(() => _digits = '$amount');
  }

  @override
  Widget build(BuildContext context) {
    if (_completed case (:final before, :final after, :final onLeave)) {
      return GoalCelebration(before: before, after: after, onLeave: onLeave);
    }
    final goals = ref.watch(goalsProvider);
    final goal =
        _sent ?? goals.value?.where((g) => g.id == widget.goalId).firstOrNull;
    if (goal == null) {
      return PlanStatePage(
        title: 'Separar plata',
        modal: true,
        value: goals,
        what: 'esta meta',
        onRetry: () => ref.invalidate(goalsProvider),
        gone: const GoalGone(),
      );
    }

    final needed = monthlyNeeded(goal, ref.watch(nowProvider));
    // Es una referencia: si aún no carga, se puede separar igual.
    final available = ref
        .watch(homeDataProvider)
        .value
        ?.byOwnership[goal.ownership];
    final tooMuch = available != null && available > 0 && _amount > available;
    // Cuánto hay ayuda a decidir cuánto separar. Si ya lo dice el aviso de
    // arriba, no se repite.
    final where = available == null || available <= 0 || tooMuch
        ? 'en tu disponible para gastar'
        : 'dentro de los ${Cop.format(available)} que tienes para gastar';
    return DiscardGuard(
      dirty: _amount > 0,
      busy: busy,
      title: '¿Salir sin separar?',
      // Después de un intento sin respuesta no se sabe.
      message: _attempt == null
          ? 'No anotamos nada para ${goal.name}.'
          : 'Si alcanzó a quedar anotado, lo ves en ${goal.name}.',
      confirmLabel: 'Salir sin separar',
      child: KeypadPage(
        title: 'Separar plata',
        amount: AmountDisplay(
          label: '¿Cuánto separas para ${goal.name}?',
          digits: _digits,
          error: _tried && _amount <= 0
              ? 'Escribe cuánto vas a separar.'
              : null,
          warning: tooMuch
              ? 'Es más de lo que tienes disponible para gastar: '
                    '${Cop.format(available)}.'
              : null,
          note: goal.done
              ? 'Ya la completaste.'
              : _amount > 0 && _amount >= goal.missing
              ? 'Con esto completas tu meta.'
              : 'Te faltan ${Cop.format(goal.missing)} para completarla.',
        ),
        fields: [
          FreshnessNotice([goalsProvider, ...homeSources]),
          if (!goal.done)
            _Shortcuts(
              children: [
                if (needed != null && needed < goal.missing)
                  AppChip(
                    label: 'Lo de este mes: ${Cop.format(needed)}',
                    onTap: () => _use(needed),
                  ),
                AppChip(
                  label: 'Todo lo que falta',
                  semanticLabel:
                      'Todo lo que falta: ${Cop.spoken(goal.missing)}',
                  onTap: () => _use(goal.missing),
                ),
              ],
            ),
          const SizedBox(height: AppSpace.sm),
          TrustNote(
            'La plata no se mueve: sigue en tu cuenta y $where. Inti solo '
            'anota cuánto es para esta meta.',
            icon: AppIcons.wallet,
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        keypad: AmountKeypad(
          digits: _digits,
          onChanged: (d) => setState(() => _digits = d),
        ),
        action: AppButton(
          label: _amount > 0
              ? 'Separar ${Cop.format(_amount)}'
              : 'Separar plata',
          loading: busy,
          loadingLabel: 'Anotando…',
          onPressed: () => _save(goal),
        ),
      ),
    );
  }
}

/// Montos de un toque, en una fila que se desliza: en teléfonos bajos deja
/// lugar para la explicación de abajo.
class _Shortcuts extends StatelessWidget {
  const _Shortcuts({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => isLargeText(context)
      ? Padding(
          padding: AppSpace.side,
          child: Wrap(spacing: AppSpace.xs, children: children),
        )
      : SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: AppSpace.side,
          child: Row(spacing: AppSpace.xs, children: children),
        );
}
