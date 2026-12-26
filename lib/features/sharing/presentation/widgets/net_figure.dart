import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// De qué cuentas habla la cifra. Lo que se dice vale solo para esas: no deber
/// nada en los grupos no es no deberle a nadie.
enum NetScope {
  /// Los grupos y las deudas sueltas.
  all(
    'Con otras personas',
    even: 'Nadie te debe y no le debes a nadie.',
    oweNothing: 'Tú no le debes a nadie.',
    owedNothing: 'A ti nadie te debe.',
  ),
  groups(
    'En tus grupos',
    even: 'En ninguno te deben ni debes.',
    oweNothing: 'En ninguno debes.',
    owedNothing: 'En ninguno te deben.',
  ),

  /// Las deudas por fuera de los grupos.
  people(
    'Entre personas',
    even: 'No queda ninguna deuda pendiente.',
    oweNothing: 'Aquí no debes nada.',
    owedNothing: 'Aquí nadie te debe.',
  );

  NetScope(
    this.label, {
    required this.even,
    required this.oweNothing,
    required this.owedNothing,
  });

  final String label;

  /// Nadie le debe a nadie.
  final String even;

  /// Te deben, y tú no debes.
  final String oweNothing;

  /// Debes, y a ti no te deben.
  final String owedNothing;
}

/// La cabecera de una lista de cuentas: cómo vas entre todas. Si no falta nada
/// por pagar, es buena noticia y el sol está arriba.
class NetHeader extends StatelessWidget {
  const NetHeader(this.totals, {required this.scope, super.key});

  final DebtTotals totals;
  final NetScope scope;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NetFigure(totals, scope: scope),
      if (totals.even)
        const Landscape(sunLevel: 0.6)
      else
        const SizedBox(height: AppSpace.lg),
    ],
  );
}

/// Lo que te deben menos lo que debes: una cifra y la frase que la explica.
class NetFigure extends StatelessWidget {
  const NetFigure(this.totals, {super.key, this.scope = NetScope.all});

  final DebtTotals totals;
  final NetScope scope;

  /// "Debes", "En total debes" o "En tus grupos debes".
  String _named(String side, {bool sum = false}) => scope == NetScope.groups
      ? '${scope.label} $side'
      : sum
      ? 'En total $side'
      : capital(side);

  @override
  Widget build(BuildContext context) {
    final t = totals;
    if (t.even) return EvenFigure(label: scope.label, caption: scope.even);
    final owed = Cop.format(t.owedToMe);
    final owe = Cop.format(t.iOwe);
    // "$0" no dice nada: hay plata pendiente, pero de un lado vale lo mismo que
    // del otro.
    if (t.net == 0) {
      return EvenFigure(
        label: scope.label,
        text: 'Quedas en cero',
        caption: 'Te deben $owed y debes lo mismo.',
      );
    }
    if (t.iOwe == 0) {
      return Figure(
        label: _named('te deben'),
        value: t.owedToMe,
        caption: scope.oweNothing,
      );
    }
    if (t.owedToMe == 0) {
      return Figure(
        label: _named('debes'),
        value: t.iOwe,
        caption: scope.owedNothing,
      );
    }
    return Figure(
      label: _named(t.net < 0 ? 'debes' : 'te deben', sum: true),
      value: t.net.abs(),
      caption: 'Te deben $owed y debes $owe.',
    );
  }
}
