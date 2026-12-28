import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/widgets/form_sheet.dart';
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

  /// Dónde empieza el nombre: después de la casilla.
  static final double _nameStart = checkPadding.left + AppSize.touch;

  /// Lo que se dice a la derecha: cuánto le toca o que no entra.
  String? get _said => share == null
      ? 'No entra'
      : total > 0
      ? Cop.format(share!)
      : null;

  /// Si el nombre y su valor caben en la misma línea sin partir ninguno.
  bool _fits(BuildContext context, double width) {
    final said = _said;
    if (said == null) return true;
    final value = longestWord(context, said, AppTypography.label);
    return _nameStart +
            longestWord(context, person.label, AppTypography.strong) +
            AppSpace.xs +
            value +
            (share == null ? 0 : AppSpace.md * 2) +
            AppSpace.gutter <=
        width;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final said = _said;
    final on = share != null;
    final toggle = MergeSemantics(
      child: RowInk(
        onTap: () {
          Haptics.select();
          onToggle(!on);
        },
        child: Padding(
          padding: checkPadding.copyWith(right: 0),
          child: Row(
            children: [
              CheckMark(value: on),
              Expanded(
                child: TitleText(
                  person.label,
                  style: AppTypography.strong.copyWith(
                    color: on ? c.ink : c.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (said == null) return toggle;
    final value = on
        ? AppChip(
            label: said,
            selected: fixed,
            semanticLabel:
                '${person.isMe ? 'Te tocan' : 'Le tocan a ${person.name}'} '
                '${Cop.spoken(share!)}. Cambiar',
            onTap: onEdit,
          )
        : Text(said, style: AppTypography.small.copyWith(color: c.inkMuted));
    return LayoutBuilder(
      builder: (context, box) => _fits(context, box.maxWidth)
          ? Row(
              children: [
                Expanded(child: toggle),
                const SizedBox(width: AppSpace.xs),
                value,
                const SizedBox(width: AppSpace.gutter),
              ],
            )
          // Con letra grande, el valor baja a su propia línea.
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                toggle,
                Padding(
                  padding: EdgeInsets.only(
                    left: _nameStart,
                    right: AppSpace.gutter,
                    bottom: AppSpace.xs,
                  ),
                  child: value,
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

/// Cambiar lo que le toca a una persona.
Future<void> askShare(
  BuildContext context, {
  required Person person,
  required int current,
  required int? fixed,
  required ValueChanged<int?> onChanged,
}) {
  final action = SheetAction('Usar este valor');
  return showFormSheet<void>(
    context,
    title: person.isMe
        ? '¿Cuánto te toca a ti?'
        : '¿Cuánto le toca a ${person.name}?',
    action: action,
    // Vale apenas se escribe: cerrarla de cualquier forma lo conserva.
    guarded: false,
    builder: (context) {
      void close() => closeWith<void>(context);
      action.onPressed = close;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyField(
            label: person.isMe ? 'Te corresponde' : 'Le corresponde',
            initial: fixed,
            hint: Cop.format(current).substring(1),
            autofocus: true,
            textInputAction: TextInputAction.done,
            help: 'Lo que quede se reparte por igual entre los demás.',
            onChanged: onChanged,
            onSubmitted: (_) => close(),
          ),
          if (fixed != null)
            Padding(
              // El botón trae su aire: su texto queda en el margen.
              padding: const EdgeInsets.only(
                left: AppSpace.gutter - AppSpace.sm,
                top: AppSpace.xs,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppButton.text(
                  label: 'Volver a partes iguales',
                  onPressed: () {
                    onChanged(null);
                    close();
                  },
                ),
              ),
            ),
        ],
      );
    },
  );
}
