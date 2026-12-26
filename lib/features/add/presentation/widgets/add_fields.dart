import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/add/presentation/widgets/details_sheet.dart';
import 'package:inti/features/transactions/domain/foreign_money.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Un dato con sus opciones a un toque, en una sola fila: el nombre a la
/// izquierda y las opciones, que se deslizan, a la derecha. Así caben todos los
/// datos entre la cifra y el teclado y ninguno queda cortado a la mitad.
///
/// Con letra grande el nombre va encima.
class FieldStrip extends StatelessWidget {
  const FieldStrip({required this.label, required this.builder, super.key});

  /// "Categoría". El lector no lo dice aquí: lo dice el grupo de opciones.
  final String label;

  /// Las opciones, con el margen que les toca.
  final Widget Function(EdgeInsets padding) builder;

  /// El más largo: los tres nombres hacen una columna.
  static const String _widest = 'Categoría';

  static double _labelWidth(BuildContext context) {
    final bold = MediaQuery.boldTextOf(context);
    final painter = TextPainter(
      text: TextSpan(
        text: _widest,
        style: bold
            ? AppTypography.label.copyWith(fontWeight: FontWeight.bold)
            : AppTypography.label,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    if (isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.sm),
          FieldLabel(label),
          builder(AppSpace.side),
        ],
      );
    }
    return Row(
      children: [
        const SizedBox(width: AppSpace.gutter),
        SizedBox(
          width: _labelWidth(context),
          child: ExcludeSemantics(
            child: Text(
              label,
              style: AppTypography.label.copyWith(
                color: context.colors.inkMuted,
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(child: builder(const EdgeInsets.only(right: AppSpace.gutter))),
      ],
    );
  }
}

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
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (accounts.settled) {
        AsyncValue(hasValue: true) => Padding(
          padding: EdgeInsets.only(
            bottom: warning == null && !missing ? 0 : AppSpace.xs,
          ),
          child: _field(),
        ),
        AsyncError(:final isLoading) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.xs),
          child: InlineNotice(
            icon: AppIcons.offline,
            title: 'No pudimos cargar tus cuentas',
            message: 'Lo que escribiste sigue aquí.',
            actionLabel: 'Reintentar',
            busyLabel: isLoading ? 'Cargando…' : null,
            onAction: () => ref.invalidate(accountsProvider),
          ),
        ),
        _ => Semantics(
          label: 'Cargando tus cuentas',
          child: const SkeletonRows(count: 1),
        ),
      };

  /// Lo que hay se dice en la moneda de la cuenta: es en la que se escribe.
  Widget _field() {
    final a = account;
    final verb = a?.isCard ?? false ? 'Debes' : 'Tienes';
    return PickField(
      label: label,
      value: a?.shortName ?? 'Elige una cuenta',
      placeholder: a == null,
      detail: a == null ? null : '$verb ${holdsText(a)}',
      semanticValue: a == null
          ? 'Sin elegir'
          : '${a.spokenName}. $verb ${holdsSpoken(a)}',
      leading: a == null ? const LeadingIcon(AppIcons.wallet) : AccountBadge(a),
      error: missing ? 'Elige una cuenta para guardarlo.' : null,
      warning: warning,
      onTap: onTap,
    );
  }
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
    final both = d.title.isNotEmpty && note.isNotEmpty;
    // Con letra grande, al lado del ícono una palabra larga o el NIT se
    // partirían: la nota va debajo, con todo el ancho.
    final below = both && isLargeText(context);
    final field = PickField(
      label: expense ? 'Comercio y nota' : 'De quién y nota',
      value: d.title.isNotEmpty
          ? d.title
          : note.isNotEmpty
          ? note
          : 'Agregar, si quieres',
      detail: both && !below ? note : null,
      semanticValue: both ? '${d.title}, $note' : null,
      placeholder: d.isEmpty,
      leading: const LeadingIcon(AppIcons.note),
      onTap: onTap,
    );
    if (!below) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        ExcludeSemantics(
          child: Padding(
            padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
            child: Text(
              note,
              style: AppTypography.body.copyWith(
                color: context.colors.inkMuted,
              ),
            ),
          ),
        ),
      ],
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
        FieldStrip(
          label: 'Categoría',
          builder: (padding) => ChoiceChips<String>(
            label: 'Categoría',
            scroll: true,
            padding: padding,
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
        ),
        if (why != null)
          Padding(
            padding: AppSpace.side.copyWith(bottom: AppSpace.xxs),
            child: FieldMessage(help: '$why. Puedes cambiarla.'),
          ),
      ],
    );
  }
}

/// "¿Es personal o del negocio?" en una fila. Viene de la cuenta y casi nunca
/// se cambia, pero tiene que estar a la vista: quien no la ve guarda el gasto
/// en el lado equivocado. Sin negocio no aparece.
class OwnershipStrip extends ConsumerWidget {
  const OwnershipStrip({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final Ownership value;
  final ValueChanged<Ownership> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(currentUserProvider).hasBusiness) {
      return const SizedBox.shrink();
    }
    if (isLargeText(context)) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.sm),
        child: OwnershipField(value: value, onChanged: onChanged),
      );
    }
    return FieldStrip(
      label: 'Es',
      builder: (padding) => ChoiceChips<Ownership>(
        label: '¿Es personal o del negocio?',
        scroll: true,
        padding: padding,
        options: [for (final o in Ownership.values) Choice(o, o.label)],
        selected: value,
        onSelected: onChanged,
      ),
    );
  }
}
