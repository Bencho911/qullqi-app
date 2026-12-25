import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// Lo que te deben menos lo que debes: una cifra y la frase que la explica.
class NetFigure extends StatelessWidget {
  const NetFigure(this.totals, {super.key, this.label = 'Cuentas claras'});

  final DebtTotals totals;

  /// Qué es, cuando no hay nada pendiente y no hay cifra que nombrar.
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = totals;
    if (t.even) {
      return EvenFigure(
        label: label,
        caption: 'Nadie te debe y no le debes a nadie.',
      );
    }
    final owed = Cop.format(t.owedToMe);
    final owe = Cop.format(t.iOwe);
    if (t.iOwe == 0) {
      return Figure(
        label: 'Te deben',
        value: t.owedToMe,
        caption: 'Tú no le debes a nadie.',
      );
    }
    if (t.owedToMe == 0) {
      return Figure(
        label: 'Debes',
        value: t.iOwe,
        caption: 'A ti nadie te debe.',
      );
    }
    return Figure(
      label: t.net < 0 ? 'En total debes' : 'En total te deben',
      value: t.net.abs(),
      caption: t.net == 0
          ? 'Te deben $owed y debes lo mismo.'
          : 'Te deben $owed y debes $owe.',
    );
  }
}
