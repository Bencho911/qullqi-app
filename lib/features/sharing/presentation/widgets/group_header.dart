import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/people_terrain.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// Cómo vas tú en el grupo y, dibujado, cómo va cada persona.
class GroupHeader extends StatelessWidget {
  const GroupHeader(this.account, {super.key});

  final GroupAccount account;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final name = a.group.name;
    final caption = a.expenses.isEmpty
        ? 'Aún no hay gastos.'
        : 'Han gastado ${Cop.format(a.spent)} en total.';
    // Quien ya salió solo aparece mientras tenga algo pendiente.
    final standing = [
      ...a.group.members,
      for (final p in a.group.former)
        if (a.balanceOf(p) != 0) p,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (a.mine == 0)
          EvenFigure(
            label: name,
            text: a.transfers.isEmpty ? 'Están a mano' : 'Estás a mano',
            caption: caption,
          )
        else
          Figure(
            label: a.mine > 0 ? 'En $name te deben' : 'En $name debes',
            value: a.mine.abs(),
            caption: caption,
          ),
        PeopleTerrain(
          // Entre dos, o si están a mano, la cifra y las filas ya cuentan lo
          // mismo: oírlo otra vez solo alarga.
          semanticLabel: standing.length < 3 || a.transfers.isEmpty
              ? null
              : Cop.spokenRow([
                  'Cómo va cada persona',
                  for (final p in standing)
                    balanceSentence(p, a.balanceOf(p), pesos: Cop.spoken),
                ]),
          people: [
            for (final p in standing)
              Standing(
                id: p.id,
                name: firstName(p.label),
                level: a.balanceOf(p),
                avatar: p.isMe ? null : PersonAvatar.of(p),
              ),
          ],
        ),
      ],
    );
  }
}
