import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/presentation/widgets/investment_gate.dart';

/// Escribir cuánto vale hoy una inversión que se lleva a mano.
class UpdateInvestmentValuePage extends ConsumerStatefulWidget {
  const UpdateInvestmentValuePage({required this.id, super.key});

  final String id;

  @override
  ConsumerState<UpdateInvestmentValuePage> createState() =>
      _UpdateInvestmentValuePageState();
}

class _UpdateInvestmentValuePageState
    extends ConsumerState<UpdateInvestmentValuePage>
    with BusyAction {
  /// Empieza vacío: se escribe el valor nuevo, no se borra el de antes.
  String _digits = '';
  bool _tried = false;

  int get _amount => AmountInput.value(_digits);

  Future<void> _save(Investment i) async {
    if (_amount <= 0) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    final ok = await runBusy(
      () => ref.read(investmentsRepositoryProvider).updateValue(i.id, _amount),
      failed: 'No pudimos guardar el valor. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(context, 'Actualizamos ${i.name}');
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final investments = ref.watch(investmentsProvider);
    final i = investments.value?.where((i) => i.id == widget.id).firstOrNull;
    if (i == null) {
      return InvestmentGate(
        title: 'Actualizar valor',
        investments: investments,
        modal: true,
      );
    }
    final now = ref.watch(nowProvider);
    final before = switch (daysBetween(i.lastSync, now)) {
      0 => 'Antes',
      1 => 'Ayer',
      _ => 'El ${dayWithYear(i.lastSync, now)}',
    };
    final gain = _amount - i.invested;
    return DiscardGuard(
      dirty: _digits.isNotEmpty && !busy,
      title: '¿Descartar este valor?',
      confirmLabel: 'Descartar valor',
      child: KeypadPage(
        title: 'Actualizar valor',
        amount: AmountDisplay(
          label: '¿Cuánto vale hoy ${i.name}?',
          digits: _digits,
          note: '$before valía ${Cop.format(i.value)}.',
          error: _tried && _amount <= 0 ? 'Escribe cuánto vale hoy.' : null,
        ),
        fields: [
          FactList(
            children: [
              FactRow.money('Pusiste', i.invested),
              if (_amount > 0)
                FactRow.money(
                  gain < 0 ? 'Con este valor pierdes' : 'Con este valor ganas',
                  gain.abs(),
                  emphasis: true,
                ),
            ],
          ),
        ],
        keypad: AmountKeypad(
          digits: _digits,
          onChanged: (d) => setState(() => _digits = d),
        ),
        action: AppButton(
          label: 'Guardar valor',
          loading: busy,
          loadingLabel: 'Guardando…',
          onPressed: () => _save(i),
        ),
      ),
    );
  }
}
