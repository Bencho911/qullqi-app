import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

/// "¿Es personal o del negocio?" en un formulario.
///
/// Sin negocio no aparece: todo es personal y no hay nada que preguntar.
class OwnershipField extends ConsumerWidget {
  const OwnershipField({
    required this.value,
    required this.onChanged,
    super.key,
    this.label = '¿Es personal o del negocio?',
  });

  final String label;
  final Ownership value;
  final ValueChanged<Ownership> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(currentUserProvider).hasBusiness) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        const SizedBox(height: AppSpace.xs),
        Padding(
          padding: AppSpace.side,
          child: Segmented<Ownership>(
            label: label,
            options: [for (final o in Ownership.values) Choice(o, o.label)],
            selected: value,
            onSelected: onChanged,
          ),
        ),
      ],
    );
  }
}
