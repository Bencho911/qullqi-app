import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/widgets/form_sheet.dart';
import 'package:inti/features/sharing/presentation/widgets/people_field.dart';
import 'package:inti/features/sharing/presentation/widgets/sheet_parts.dart';

/// Quiénes te deben su parte de una cuenta. Devuelve `true` si se pide
/// anotarlo.
///
/// Los nombres viven en la pantalla ([names], [concept]): cerrar la hoja no
/// los borra.
Future<bool> askDebtors(
  BuildContext context, {
  required PeopleDraft names,
  required TextEditingController concept,
  required int max,
  required int Function() perPerson,
  required VoidCallback onChanged,
}) async {
  final action = SheetAction(_labelFor(names));
  final save = await showFormSheet<bool>(
    context,
    title: '¿Quiénes te deben?',
    action: action,
    // Los nombres viven en la pantalla: cerrarla no pierde nada.
    guarded: false,
    builder: (_) => _DebtorsForm(
      action: action,
      names: names,
      concept: concept,
      max: max,
      perPerson: perPerson,
      onChanged: onChanged,
    ),
  );
  return save ?? false;
}

String _labelFor(PeopleDraft names) => switch (names.names.length) {
  0 => 'Anotar deudas',
  1 => 'Anotar 1 deuda',
  final n => 'Anotar $n deudas',
};

class _DebtorsForm extends StatefulWidget {
  const _DebtorsForm({
    required this.action,
    required this.names,
    required this.concept,
    required this.max,
    required this.perPerson,
    required this.onChanged,
  });

  final SheetAction action;
  final PeopleDraft names;
  final TextEditingController concept;
  final int max;

  /// Cambia al agregar a alguien que no se había contado.
  final int Function() perPerson;
  final VoidCallback onChanged;

  @override
  State<_DebtorsForm> createState() => _DebtorsFormState();
}

class _DebtorsFormState extends State<_DebtorsForm> {
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    widget.action.onPressed = _save;
  }

  void _changed() {
    widget.action.label = _labelFor(widget.names);
    widget.onChanged();
    setState(() {});
  }

  void _save() {
    setState(() => _tried = true);
    if (!widget.names.ready) return revealErrors(context);
    closeWith(context, true);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetText(
        'Si pagaste tú, cada persona te debe '
        '${Cop.format(widget.perPerson())}.',
      ),
      PeopleField(
        draft: widget.names,
        label: 'Personas',
        max: widget.max,
        onChanged: _changed,
        error: _tried ? widget.names.missing : null,
      ),
      const SizedBox(height: AppSpace.lg),
      AppField(
        label: '¿De qué fue la cuenta? (opcional)',
        hint: 'Ej. cena de Sofía',
        controller: widget.concept,
        maxLength: 40,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onChanged: (_) => _changed(),
      ),
    ],
  );
}
