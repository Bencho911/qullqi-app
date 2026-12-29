import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/shared_goal_celebration.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// Separar plata para una meta compartida, tuya o de otra persona. No mueve
/// nada: solo lo anota.
class PutAsidePage extends ConsumerStatefulWidget {
  const PutAsidePage({required this.goalId, super.key});

  final String goalId;

  @override
  ConsumerState<PutAsidePage> createState() => _PutAsidePageState();
}

class _PutAsidePageState extends ConsumerState<PutAsidePage>
    with BusyAction<PutAsidePage> {
  String _digits = '';
  String _who = meId;
  final _request = RequestKey();
  bool _tried = false;

  /// El primer intento de separar esto y la meta como estaba antes. Si se anotó
  /// y se perdió la respuesta, la meta ya lo trae: al reintentar no se cuenta
  /// dos veces.
  ({String id, SharedGoal before})? _attempt;

  /// La meta antes y después, si esto la completó, y cómo decir lo que quedó.
  ({SharedGoal before, SharedGoal after, VoidCallback tell})? _completed;

  /// La meta como estaba al guardar: mientras la pantalla se va, lo que falta
  /// no cambia bajo lo que se acaba de escribir.
  SharedGoal? _sent;

  int get _amount => AmountInput.value(_digits);

  Future<void> _save(SharedGoal g, Person who) async {
    setState(() => _tried = true);
    final amount = _amount;
    if (amount <= 0) return revealErrors(context);
    final now = dateOnly(ref.read(clockProvider)());
    final repo = ref.read(sharedGoalsRepositoryProvider);
    final id = _request.of((g.id, who.id, amount));
    if (_attempt?.id != id) _attempt = (id: id, before: g);
    final before = _attempt!.before;
    _sent = before;
    final ok = await runBusy(
      () => repo.contribute(g.id, who.id, amount, requestId: id),
      failed: 'No pudimos anotarlo. Lo que escribiste sigue aquí.',
    );
    if (!ok) _sent = null;
    if (!ok || !mounted) return;
    // Un cero de más se nota al ver la meta: ahí mismo se deshace.
    void tell() {
      final money = Cop.format(amount);
      final still = who.isMe
          ? 'Siguen separados $money'
          : 'Siguen anotados $money de ${who.name}';
      showUndo(
        context,
        '${putLine(who, amount)} para ${g.name}',
        undo: () => repo.undoContribution(g.id, requestId: id),
        undone: '${g.name} quedó como estaba',
        failed: 'No pudimos deshacerlo. $still para ${g.name}.',
      );
    }

    final after = before.withContribution(
      SharedContribution(personId: who.id, amount: amount, date: now),
    );
    if (after.done && !before.done) {
      setState(() => _completed = (before: before, after: after, tell: tell));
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
    if (_completed case (:final before, :final after, :final tell)) {
      return PopScope(
        // Se dice al volver a la meta: aquí taparía los botones.
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) tell();
        },
        child: SharedGoalCelebration(before: before, after: after),
      );
    }
    final goals = ref.watch(sharedGoalsProvider);
    final g =
        _sent ?? goals.value?.where((g) => g.id == widget.goalId).firstOrNull;
    if (g == null) return _missing(goals);

    final who = g.member(_who) ?? g.members.first;
    final left = Cop.format(g.missing);
    // Lo que falta de su parte, si todas fueran iguales.
    final part = g.fairShare - (g.byMember[who.id] ?? 0);
    return DiscardGuard(
      dirty: _amount > 0 || _who != meId,
      busy: busy,
      title: '¿Salir sin separar?',
      // Después de un intento sin respuesta no se sabe.
      message: _attempt == null
          ? 'No anotamos nada para ${g.name}.'
          : 'Si alcanzó a quedar anotado, lo ves en ${g.name}.',
      confirmLabel: 'Salir sin separar',
      child: KeypadPage(
        title: 'Separar plata',
        amount: AmountDisplay(
          label: who.isMe
              ? '¿Cuánto separas para ${g.name}?'
              : '¿Cuánto puso ${who.name} para ${g.name}?',
          digits: _digits,
          error: _tried && _amount <= 0 ? 'Escribe cuánto fue.' : null,
          note: _amount > 0 && _amount >= g.missing
              ? 'Con esto completan la meta.'
              : 'Faltan $left para completarla.',
        ),
        fields: [
          if (g.missing > 0)
            _Shortcuts(
              children: [
                if (part > 0 && part < g.missing)
                  AppChip(
                    label: who.isMe
                        ? 'Tu parte: ${Cop.format(part)}'
                        : 'Su parte: ${Cop.format(part)}',
                    onTap: () => _use(part),
                  ),
                AppChip(
                  label: 'Todo lo que falta',
                  semanticLabel: 'Todo lo que falta: ${Cop.spoken(g.missing)}',
                  onTap: () => _use(g.missing),
                ),
              ],
            ),
          const SizedBox(height: AppSpace.sm),
          const FieldLabel('¿De quién es esta plata?'),
          ChoiceChips<String>(
            label: '¿De quién es esta plata?',
            scroll: true,
            options: [for (final m in g.members) Choice(m.id, m.label)],
            selected: who.id,
            onSelected: (id) => setState(() => _who = id),
          ),
          const SizedBox(height: AppSpace.sm),
          const TrustNote(
            'La plata no se mueve: Inti solo anota de quién es y cuánto.',
            icon: AppIcons.wallet,
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        keypad: AmountKeypad(
          digits: _digits,
          onChanged: (d) => setState(() => _digits = d),
        ),
        action: AppButton(
          label: _amount == 0
              ? 'Separar plata'
              : who.isMe
              ? 'Separar ${Cop.format(_amount)}'
              : 'Anotar ${Cop.format(_amount)}',
          loading: busy,
          loadingLabel: 'Anotando…',
          onPressed: () => _save(g, who),
        ),
      ),
    );
  }

  /// Sin la meta no hay para qué separar.
  Widget _missing(AsyncValue<List<SharedGoal>> goals) => MissingPage(
    title: 'Separar plata',
    modal: true,
    what: 'esta meta',
    value: goals,
    onRetry: () => ref.invalidate(sharedGoalsProvider),
    rows: 2,
    gone: StateView(
      mood: StateMood.nothing,
      title: 'Esta meta ya no existe',
      message: 'No anotamos nada.',
      actionLabel: 'Volver',
      onAction: context.leave,
    ),
  );
}

/// Montos de un toque. Van en una fila que se desliza: en un teléfono bajo,
/// dos filas dejarían fuera de la vista de quién es la plata.
class _Shortcuts extends StatelessWidget {
  const _Shortcuts({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => isLargeText(context)
      ? Padding(
          padding: AppSpace.side,
          child: Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            children: children,
          ),
        )
      : SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: AppSpace.side,
          child: Row(spacing: AppSpace.xs, children: children),
        );
}
