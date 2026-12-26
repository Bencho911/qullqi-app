import 'package:flutter/material.dart';

import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Dónde fue y lo que haga falta recordar. Nada es obligatorio.
@immutable
class Details {
  const Details({this.title = '', this.note = '', this.nit = ''});

  final String title;
  final String note;

  /// Solo si vino de una factura.
  final String nit;

  bool get isEmpty => title.isEmpty && note.isEmpty && nit.isEmpty;

  /// Lo que se guarda como nota.
  String get fullNote =>
      sentences([if (nit.isNotEmpty) 'NIT $nit', if (note.isNotEmpty) note]);

  @override
  bool operator ==(Object other) =>
      other is Details &&
      other.title == title &&
      other.note == note &&
      other.nit == nit;

  @override
  int get hashCode => Object.hash(title, note, nit);
}

/// Hoja para escribir el comercio y la nota. Los comercios recientes van a un
/// toque: casi siempre es uno de siempre.
///
/// Cerrarla es estar listo: devuelve lo escrito también si se baja con el dedo,
/// se toca fuera o se usa la X. Nadie espera perder el comercio por eso.
Future<Details> editDetails(
  BuildContext context, {
  required Details details,
  required TransactionKind kind,
  List<String> recent = const [],
}) async {
  var written = details;
  await showAppSheet<void>(
    context,
    title: kind == TransactionKind.income ? '¿De quién fue?' : '¿Dónde fue?',
    builder: (context) => _DetailsForm(
      details: details,
      kind: kind,
      recent: recent,
      onChanged: (d) => written = d,
    ),
    footer: (context) => AppButton(
      label: 'Usar estos datos',
      onPressed: () => Navigator.of(context).pop(),
    ),
  );
  return written;
}

class _DetailsForm extends StatefulWidget {
  const _DetailsForm({
    required this.details,
    required this.kind,
    required this.recent,
    required this.onChanged,
  });

  final Details details;
  final TransactionKind kind;
  final List<String> recent;

  /// Recibe lo que va escrito, en cada letra.
  final ValueChanged<Details> onChanged;

  @override
  State<_DetailsForm> createState() => _DetailsFormState();
}

class _DetailsFormState extends State<_DetailsForm> {
  late final _title = TextEditingController(text: widget.details.title);
  late final _note = TextEditingController(text: widget.details.note);
  late final _nit = TextEditingController(text: widget.details.nit);

  /// Solo se pregunta el NIT si se leyó de una factura.
  late final bool _hasNit = widget.details.nit.isNotEmpty;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _nit.dispose();
    super.dispose();
  }

  void _changed() => widget.onChanged(
    Details(
      title: _title.text.trim(),
      note: _note.text.trim(),
      nit: _nit.text.trim(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final income = widget.kind == TransactionKind.income;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.recent.isNotEmpty && widget.details.title.isEmpty) ...[
          ChoiceChips<String>(
            label: 'Recientes',
            scroll: true,
            selected: null,
            options: [for (final r in widget.recent) Choice(r, r)],
            onSelected: (r) {
              _title.text = r;
              _changed();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        AppField(
          label: income ? 'Persona o empresa' : 'Comercio o persona',
          controller: _title,
          hint: income ? 'Ej. Studio Norte' : 'Ej. Éxito Calle 80',
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          onChanged: (_) => _changed(),
        ),
        if (_hasNit) ...[
          const SizedBox(height: AppSpace.md),
          AppField(
            label: 'NIT',
            controller: _nit,
            maxLength: 20,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _changed(),
          ),
        ],
        const SizedBox(height: AppSpace.md),
        AppField(
          label: 'Nota (si quieres)',
          controller: _note,
          hint: 'Ej. almuerzo con un cliente',
          maxLength: 140,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onChanged: (_) => _changed(),
          onSubmitted: (_) => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
