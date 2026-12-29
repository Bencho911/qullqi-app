import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

/// Las personas que se van agregando en un [PeopleField].
///
/// Cuenta también el nombre que se está escribiendo: nadie se queda por fuera
/// por no haber tocado "Agregar".
class PeopleDraft {
  PeopleDraft([Iterable<String> initial = const []]) : added = [...initial];

  final List<String> added;
  final TextEditingController text = TextEditingController();

  String get typed => text.text.trim();

  /// Cómo quedó escrito alguien que ya se agregó, si es la misma persona.
  String? _same(String name) =>
      added.where((a) => sameName(a, name)).firstOrNull;

  bool has(String name) => _same(name) != null;

  /// Por qué lo escrito no se puede agregar, si es así.
  String? get problem {
    if (isMyself(typed)) return 'Tú ya estás. Escribe a las demás personas.';
    final there = _same(typed);
    return there == null
        ? null
        : 'Ya está $there. Si es otra persona, agrégale el apellido.';
  }

  List<String> get names => [
    ...added,
    if (typed.isNotEmpty && problem == null) typed,
  ];

  bool get isEmpty => names.isEmpty;

  /// Se puede guardar: hay alguien y lo que está escrito sirve.
  bool get ready => !isEmpty && problem == null;

  /// Qué falta para poder guardar.
  String? get missing =>
      problem ?? (isEmpty ? 'Agrega al menos a una persona.' : null);

  /// Pasa lo escrito a la lista. Devuelve `false` si no se pudo.
  bool commit() {
    if (typed.isEmpty || problem != null) return false;
    added.add(typed);
    text.clear();
    return true;
  }

  void dispose() => text.dispose();
}

/// Agregar personas: se escribe un nombre o se toca a alguien con quien ya
/// compartiste algo. "Siguiente" agrega y sigue escribiendo, sin cerrar el
/// teclado.
class PeopleField extends ConsumerStatefulWidget {
  const PeopleField({
    required this.draft,
    required this.onChanged,
    required this.max,
    super.key,
    this.label = '¿Con quién?',
    this.help,
    this.error,
    this.focusNode,
    this.autofocus = false,
  });

  final PeopleDraft draft;
  final VoidCallback onChanged;

  /// Cuántas personas caben, sin contarte a ti.
  final int max;
  final String label;
  final String? help;
  final String? error;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Más sugerencias que esto ya no se leen de un vistazo.
  static const int _suggested = 6;

  @override
  ConsumerState<PeopleField> createState() => _PeopleFieldState();
}

class _PeopleFieldState extends ConsumerState<PeopleField> {
  late final FocusNode _ownFocus = FocusNode();

  /// Se intentó agregar algo que no sirve. Mientras se escribe no se corrige:
  /// "Ana" puede ir camino a "Ana María".
  bool _rejected = false;

  FocusNode get _focus => widget.focusNode ?? _ownFocus;
  PeopleDraft get _draft => widget.draft;

  @override
  void dispose() {
    _ownFocus.dispose();
    super.dispose();
  }

  void _commit() {
    if (_draft.commit()) {
      Haptics.select();
      widget.onChanged();
      if (_draft.added.length < widget.max) _focus.requestFocus();
    } else if (_draft.problem != null) {
      Haptics.reject();
      setState(() => _rejected = true);
      _focus.requestFocus();
    }
  }

  void _typed() {
    setState(() => _rejected = false);
    widget.onChanged();
  }

  void _add(String name) {
    Haptics.select();
    _draft.added.add(name);
    _draft.text.clear();
    widget.onChanged();
  }

  void _remove(String name) {
    Haptics.select();
    _draft.added.remove(name);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final typed = _draft.typed;
    final full = _draft.added.length >= widget.max;
    final suggestions = [
      for (final name in ref.watch(knownPeopleProvider))
        if (!full &&
            !_draft.has(name) &&
            nameKey(name).contains(nameKey(typed)))
          name,
    ].take(PeopleField._suggested);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: widget.label,
          hint: 'Nombre',
          controller: _draft.text,
          focusNode: _focus,
          autofocus: widget.autofocus,
          enabled: !full,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          textInputAction: typed.isEmpty
              ? TextInputAction.done
              : TextInputAction.next,
          onChanged: (_) => _typed(),
          onSubmitted: (_) => _commit(),
          help: full
              ? 'Son ${widget.max + 1} contigo, lo máximo que caben.'
              : widget.help,
          error: _rejected ? _draft.problem : widget.error,
          suffix: typed.isEmpty
              ? null
              : CircleButton(
                  icon: AppIcons.add,
                  tooltip: 'Agregar a $typed',
                  onTap: _commit,
                ),
        ),
        if (_draft.added.isNotEmpty || suggestions.isNotEmpty)
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xs),
            child: Wrap(
              spacing: AppSpace.xs,
              // Con texto grande el chip llena su área táctil: sin esto las
              // filas quedarían pegadas.
              runSpacing: isLargeText(context) ? AppSpace.xs : 0,
              children: [
                for (final name in _draft.added)
                  AppChip(
                    label: name,
                    selected: true,
                    trailingIcon: AppIcons.close,
                    semanticLabel: 'Quitar a $name',
                    onTap: () => _remove(name),
                  ),
                for (final name in suggestions)
                  AppChip(
                    label: name,
                    icon: AppIcons.add,
                    semanticLabel: 'Agregar a $name',
                    onTap: () => _add(name),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
