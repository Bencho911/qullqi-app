import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/people_terrain.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';

/// La cuenta que se escribe y, grande, cuánto pone cada persona. Debajo, todos
/// de pie sobre un terreno plano: ponen lo mismo.
class SplitResult extends StatelessWidget {
  const SplitResult({
    required this.digits,
    required this.split,
    required this.names,
    required this.onShare,
    super.key,
    this.error,
    this.drawn = true,
  });

  final String digits;
  final BillSplit split;

  /// Quienes ya tienen nombre, sin contarte a ti.
  final List<String> names;
  final VoidCallback onShare;
  final String? error;

  /// `false` en pantallas bajas: el dibujo le quitaría sitio a los datos.
  final bool drawn;

  /// Con cada tecla se oyen el valor y el resultado, en un solo aviso, y no se
  /// repiten al recorrer la pantalla.
  String get _spoken => digits.isEmpty
      ? '¿Cuánto fue la cuenta? Sin monto'
      : 'La cuenta: ${Cop.spoken(split.bill)}. Cada persona pone '
            '${Cop.spoken(split.perPerson)}';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final empty = digits.isEmpty;
    final n = split.people;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          explicitChildNodes: true,
          liveRegion: true,
          label: _spoken,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: AppSpace.side,
                child: ExcludeSemantics(child: _Bill(digits: digits)),
              ),
              Padding(
                padding: AppSpace.side,
                child: FieldMessage(error: error),
              ),
              Padding(
                padding: AppSpace.side.copyWith(top: AppSpace.xs),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppSize.touch),
                  child: Row(
                    children: [
                      Expanded(
                        child: ExcludeSemantics(
                          child: Text(
                            'Cada persona pone',
                            style: AppTypography.strong.copyWith(color: c.ink),
                          ),
                        ),
                      ),
                      if (!empty) ShareSplitChip(onTap: onShare, onSky: true),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: AppSpace.side.copyWith(
                  bottom: drawn ? 0 : AppSpace.md,
                ),
                child: ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    // Sigue a los dedos: no cuenta desde el valor anterior.
                    child: MoneyText(
                      split.perPerson,
                      animate: false,
                      style: AppTypography.display,
                      color: empty ? c.onSkyMuted : c.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (drawn) ...[
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xxs),
            child: Text(
              split.tip == 0
                  ? 'Sin propina, entre $n.'
                  : 'Con ${Cop.format(split.tip)} de propina, entre $n.',
              semanticsLabel: split.tip == 0
                  ? null
                  : 'Con ${Cop.spoken(split.tip)} de propina, entre $n.',
              style: AppTypography.body.copyWith(color: c.onSkyMuted),
            ),
          ),
          PeopleTerrain(
            plot: 0,
            showNames: false,
            // Cuántas son ya lo dice la frase de arriba; quiénes, no.
            semanticLabel: names.isEmpty
                ? null
                : 'Entre ${joinNames([...names, 'tú'])}',
            people: [
              const Standing(
                id: meId,
                name: 'Tú',
                avatar: PersonAvatar('Tú', isMe: true),
              ),
              for (var i = 0; i < n - 1; i++)
                Standing(
                  id: '$i',
                  name: '',
                  avatar: i < names.length
                      ? PersonAvatar(names[i])
                      : const LeadingIcon(AppIcons.person),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Manda por chat cuánto pone cada persona.
class ShareSplitChip extends StatelessWidget {
  const ShareSplitChip({required this.onTap, super.key, this.onSky = false});

  final VoidCallback onTap;
  final bool onSky;

  @override
  Widget build(BuildContext context) => AppChip(
    label: 'Compartir',
    icon: AppIcons.share,
    semanticLabel: 'Compartir cuánto pone cada persona',
    onSky: onSky,
    onTap: onTap,
  );
}

/// El valor que se está escribiendo. El sol es el cursor.
class _Bill extends StatelessWidget {
  const _Bill({required this.digits});

  final String digits;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      spacing: AppSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '¿Cuánto fue la cuenta?',
          style: AppTypography.body.copyWith(color: c.onSkyMuted),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              Cop.format(AmountInput.value(digits)),
              style: AppTypography.heading.copyWith(
                color: digits.isEmpty ? c.onSkyMuted : c.ink,
                fontFeatures: AppTypography.tabular,
              ),
            ),
            const SizedBox(width: AppSpace.xxs),
            Container(width: 3, height: 22, color: c.sun),
          ],
        ),
      ],
    );
  }
}
