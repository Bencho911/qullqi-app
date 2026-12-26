import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// La cabecera de una lista de cuentas: cómo vas entre todas. Si no falta nada
/// por pagar, es buena noticia y el sol está arriba.
class NetHeader extends StatelessWidget {
  const NetHeader(this.totals, {required this.label, super.key, this.where});

  final DebtTotals totals;

  /// Ver [NetFigure].
  final String label;
  final String? where;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NetFigure(totals, label: label, where: where),
      if (totals.even)
        const Landscape(sunLevel: 0.6)
      else
        const SizedBox(height: AppSpace.lg),
    ],
  );
}

/// Lo que te deben menos lo que debes: una cifra y la frase que la explica.
class NetFigure extends StatelessWidget {
  const NetFigure(this.totals, {required this.label, super.key, this.where});

  final DebtTotals totals;

  /// De qué se habla cuando no hay cifra que nombrar: "Con otras personas".
  final String label;

  /// De dónde sale la cifra, si no es de todo: "En tus grupos" debes $130.000.
  final String? where;

  String _named(String side, {bool sum = false}) => where != null
      ? '$where $side'
      : sum
      ? 'En total $side'
      : capital(side);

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
    // "$0" no dice nada: hay plata pendiente, pero de un lado vale lo mismo que
    // del otro.
    if (t.net == 0) {
      return EvenFigure(
        label: label,
        text: 'Quedas en cero',
        caption: 'Te deben $owed y debes lo mismo.',
      );
    }
    if (t.iOwe == 0) {
      return Figure(
        label: _named('te deben'),
        value: t.owedToMe,
        caption: 'Tú no le debes a nadie.',
      );
    }
    if (t.owedToMe == 0) {
      return Figure(
        label: _named('debes'),
        value: t.iOwe,
        caption: 'A ti nadie te debe.',
      );
    }
    return Figure(
      label: _named(t.net < 0 ? 'debes' : 'te deben', sum: true),
      value: t.net.abs(),
      caption: 'Te deben $owed y debes $owe.',
    );
  }
}
