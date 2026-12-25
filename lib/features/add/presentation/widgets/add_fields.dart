import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/add/presentation/widgets/details_sheet.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// De qué cuenta sale. Mientras cargan (o si fallan), el monto se puede ir
/// escribiendo.
class PaidWithField extends ConsumerWidget {
  const PaidWithField({
    required this.accounts,
    required this.label,
    required this.account,
    required this.missing,
    required this.warning,
    required this.onTap,
    super.key,
  });

  final AsyncValue<List<Account>> accounts;
  final String label;
  final Account? account;

  /// Se intentó guardar sin cuenta.
  final bool missing;
  final String? warning;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (accounts) {
    AsyncValue(hasValue: true) => Padding(
      padding: EdgeInsets.only(
        bottom: warning == null && !missing ? 0 : AppSpace.xs,
      ),
      child: AccountField(
        label: label,
        account: account,
        error: missing ? 'Elige una cuenta para guardarlo.' : null,
        warning: warning,
        onTap: onTap,
      ),
    ),
    AsyncError() => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xs),
      child: InlineNotice(
        icon: AppIcons.offline,
        title: 'No pudimos cargar tus cuentas',
        message: 'Lo que escribiste sigue aquí.',
        actionLabel: 'Reintentar',
        onAction: () => ref.invalidate(accountsProvider),
      ),
    ),
    _ => Semantics(
      label: 'Cargando tus cuentas',
      child: const SkeletonRows(count: 1),
    ),
  };
}

/// Dónde fue y la nota, en una fila que abre su hoja.
class DetailsField extends StatelessWidget {
  const DetailsField({
    required this.details,
    required this.expense,
    required this.onTap,
    super.key,
  });

  final Details details;
  final bool expense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = details;
    final note = d.fullNote;
    return PickField(
      label: expense ? 'Comercio y nota' : 'De quién y nota',
      value: d.title.isNotEmpty
          ? d.title
          : note.isNotEmpty
          ? note
          : 'Agregar, si quieres',
      detail: d.title.isEmpty || note.isEmpty ? null : note,
      placeholder: d.isEmpty,
      leading: const LeadingIcon(AppIcons.note),
      onTap: onTap,
    );
  }
}

/// Las categorías de siempre a un toque y las demás en su lista. No es
/// obligatoria: sin elegir, queda en Otros.
class CategoryField extends StatelessWidget {
  const CategoryField({
    required this.quick,
    required this.selected,
    required this.why,
    required this.onSelected,
    required this.onMore,
    super.key,
  });

  final List<String> quick;
  final String? selected;
  final String? why;
  final ValueChanged<String> onSelected;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    // La elegida siempre a la vista, aunque no sea de las de siempre.
    final ids = [
      if (selected != null && !quick.contains(selected)) selected!,
      ...quick,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // El grupo de abajo ya dice el nombre al lector de pantalla.
        const ExcludeSemantics(child: FieldLabel('Categoría')),
        ChoiceChips<String>(
          label: 'Categoría',
          scroll: true,
          selected: selected,
          options: [
            for (final c in ids.map(Categories.byId))
              Choice(c.id, c.name, icon: c.icon),
          ],
          onSelected: onSelected,
          trailing: AppChip(
            label: 'Más',
            trailingIcon: AppIcons.expand,
            semanticLabel: 'Más categorías',
            onTap: onMore,
          ),
        ),
        if (why != null)
          Padding(
            padding: AppSpace.side,
            child: FieldMessage(help: '$why. Puedes cambiarla.'),
          ),
      ],
    );
  }
}
