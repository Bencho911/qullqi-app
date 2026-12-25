import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/sheet_parts.dart';

/// Una persona: si entra en el gasto y cuánto le toca. El valor se puede tocar
/// para cambiarlo; los demás se ajustan solos.
class ShareRow extends StatelessWidget {
  const ShareRow({
    required this.person,
    required this.share,
    required this.fixed,
    required this.total,
    required this.onToggle,
    required this.onEdit,
    super.key,
  });

  final Person person;

  /// `null` si no entra.
  final int? share;
  final bool fixed;
  final int total;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final value = share;
    return Padding(
      padding: const EdgeInsets.only(right: AppSpace.gutter),
      child: Row(
        children: [
          Expanded(
            child: CheckTile(
              // La casilla trae su propio aire: así queda alineada al texto.
              padding: const EdgeInsets.only(left: AppSpace.xxs + 1),
              label: person.label,
              value: value != null,
              onChanged: onToggle,
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          if (value == null)
            Text(
              'No entra',
              style: AppTypography.small.copyWith(color: c.inkMuted),
            )
          else if (total > 0)
            AppChip(
              label: Cop.format(value),
              selected: fixed,
              semanticLabel:
                  '${person.isMe ? 'Te tocan' : 'Le tocan a ${person.name}'} '
                  '${Cop.spoken(value)}. Cambiar',
              onTap: onEdit,
            ),
        ],
      ),
    );
  }
}

/// Dice si el reparto cuadra y, si no, qué sobra o qué falta.
class SplitMessage extends StatelessWidget {
  const SplitMessage({
    required this.split,
    required this.amount,
    required this.tried,
    required this.touched,
    super.key,
  });

  final ExpenseSplit split;
  final int amount;
  final bool tried;

  /// Alguien tiene un valor propio.
  final bool touched;

  @override
  Widget build(BuildContext context) {
    if (split.shares.isEmpty) {
      return FieldMessage(
        help: tried ? null : 'Marca quiénes entran en este gasto.',
        error: tried ? 'Marca al menos a una persona.' : null,
      );
    }
    if (amount == 0) return const FieldMessage();
    if (split.left > 0) {
      return FieldMessage(
        error: 'Faltan ${Cop.format(split.left)} por repartir.',
      );
    }
    if (split.left < 0) {
      return FieldMessage(
        error:
            'El reparto se pasa por ${Cop.format(-split.left)}. Baja algún '
            'valor.',
      );
    }
    return FieldMessage(
      help: touched
          ? 'Cuadra: entre todos suman ${Cop.format(amount)}.'
          : 'En partes iguales. Toca un valor para cambiarlo.',
    );
  }
}

/// Cambiar lo que le toca a una persona. Vale apenas se escribe: cerrar la hoja
/// de cualquier forma lo conserva.
Future<void> askShare(
  BuildContext context, {
  required Person person,
  required int current,
  required int? fixed,
  required ValueChanged<int?> onChanged,
}) => showAppSheet<void>(
  context,
  title: person.isMe
      ? '¿Cuánto te toca a ti?'
      : '¿Cuánto le toca a ${person.name}?',
  builder: (context) =>
      _ShareForm(fixed: fixed, current: current, onChanged: onChanged),
);

class _ShareForm extends StatelessWidget {
  const _ShareForm({
    required this.fixed,
    required this.current,
    required this.onChanged,
  });

  final int? fixed;
  final int current;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MoneyField(
        label: 'Le corresponde',
        initial: fixed,
        hint: Cop.format(current).substring(1),
        autofocus: true,
        textInputAction: TextInputAction.done,
        help: 'Lo que quede se reparte por igual entre los demás.',
        onChanged: onChanged,
        onSubmitted: (_) => closeWith<void>(context),
      ),
      const SizedBox(height: AppSpace.sm),
      SheetButtons(
        children: [
          AppButton(
            label: 'Usar este valor',
            onPressed: () => closeWith<void>(context),
          ),
          if (fixed != null)
            AppButton.text(
              label: 'Volver a partes iguales',
              expand: true,
              onPressed: () {
                onChanged(null);
                closeWith<void>(context);
              },
            ),
        ],
      ),
    ],
  );
}
