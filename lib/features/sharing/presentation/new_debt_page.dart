import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/ask_sheet.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';

/// Por qué se suele prestar plata, para no escribirlo.
const _ideas = ['Almuerzo', 'Préstamo', 'Mercado', 'Taxi', 'Entradas'];

/// Anotar una deuda: de qué lado, cuánto, con quién, para qué y desde cuándo.
class NewDebtPage extends ConsumerStatefulWidget {
  const NewDebtPage({super.key});

  @override
  ConsumerState<NewDebtPage> createState() => _NewDebtPageState();
}

class _NewDebtPageState extends ConsumerState<NewDebtPage>
    with BusyAction<NewDebtPage> {
  String _digits = '';
  DebtDirection _side = DebtDirection.theyOweMe;
  String _person = '';
  String _concept = '';

  /// `null` es hoy.
  DateTime? _date;
  final _request = RequestKey();
  bool _tried = false;

  int get _amount => AmountInput.value(_digits);
  bool get _mine => _side == DebtDirection.theyOweMe;
  String get _question => _mine ? '¿Quién te debe?' : '¿A quién le debes?';

  /// Por qué no sirve el nombre, si es así.
  static String? _problemWith(String name) => name.length < 2
      ? 'Escribe un nombre de al menos 2 letras.'
      : isMyself(name)
      ? 'Escribe el nombre de la otra persona.'
      : null;

  Future<void> _askPerson(List<String> known) => askInSheet(
    context,
    title: _question,
    label: 'Nombre',
    value: _person,
    done: 'Usar este nombre',
    capitalization: TextCapitalization.words,
    suggestions: known,
    onChanged: (v) => setState(() => _person = v),
    validate: _problemWith,
  );

  Future<void> _askConcept() => askInSheet(
    context,
    title: '¿Para qué fue?',
    label: 'Motivo',
    hint: 'Ej. boletas de cine',
    value: _concept,
    done: 'Usar este motivo',
    suggestions: _ideas,
    onChanged: (v) => setState(() => _concept = v),
  );

  Future<void> _askDate() async {
    final today = dateOnly(ref.read(nowProvider));
    final picked = await pickDate(
      context,
      title: '¿Desde cuándo?',
      initial: _date ?? today,
      first: DateTime(today.year - 10),
      last: today,
    );
    if (picked != null && mounted) {
      setState(() => _date = picked == today ? null : picked);
    }
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_amount <= 0 || _problemWith(_person) != null) {
      return revealErrors(context);
    }
    final ok = await runBusy(
      () => ref
          .read(debtsRepositoryProvider)
          .add(
            person: _person,
            amount: _amount,
            direction: _side,
            concept: _concept,
            date: _date,
            requestId: _request.of((_side, _person, _amount, _concept, _date)),
          ),
      failed: 'No pudimos anotar la deuda. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    final amount = Cop.format(_amount);
    showToast(
      context,
      _mine
          ? 'Anotamos que $_person te debe $amount'
          : 'Anotamos que le debes $amount a $_person',
    );
    context.finish();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowProvider);
    // Se piden desde ya para que estén listas al abrir la hoja.
    final known = ref.watch(knownPeopleProvider);
    final large = isLargeText(context);
    final since = _date == null ? 'hoy' : dayOf(_date!, now);
    final side = Segmented<DebtDirection>(
      label: '¿Quién le debe a quién?',
      onSky: !large,
      dense: !large,
      options: [for (final d in DebtDirection.values) Choice(d, d.label)],
      selected: _side,
      onSelected: (d) => setState(() => _side = d),
    );
    final amount = AmountDisplay(
      label: _mine ? '¿Cuánto te deben?' : '¿Cuánto debes?',
      digits: _digits,
      error: _tried && _amount <= 0 ? 'Escribe cuánto es.' : null,
    );
    return DiscardGuard(
      dirty:
          _amount > 0 ||
          _person.isNotEmpty ||
          _concept.isNotEmpty ||
          _date != null ||
          !_mine,
      busy: busy,
      title: '¿Descartar esta deuda?',
      confirmLabel: 'Descartar deuda',
      child: KeypadPage(
        title: 'Deuda nueva',
        // Con texto grande no cabe en la barra: baja con los demás datos.
        titleWidget: large ? null : SizedBox(width: 232, child: side),
        // El selector llena la barra: sin aire la pregunta queda pegada.
        amount: large
            ? amount
            : Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: amount,
              ),
        fields: [
          if (large)
            Padding(
              padding: AppSpace.side.copyWith(bottom: AppSpace.sm),
              child: side,
            ),
          PickField(
            label: _question,
            leading: _person.isEmpty
                ? const LeadingIcon(AppIcons.person)
                : PersonAvatar(_person),
            value: _person.isEmpty ? 'Escribe o elige' : _person,
            placeholder: _person.isEmpty,
            semanticValue: _person.isEmpty ? 'Falta' : null,
            error: _tried ? _problemWith(_person) : null,
            onTap: () => unawaited(_askPerson(known)),
          ),
          PickField(
            label: '¿Para qué fue?',
            leading: const LeadingIcon(AppIcons.note),
            value: _concept.isEmpty ? 'Opcional' : _concept,
            placeholder: _concept.isEmpty,
            onTap: () => unawaited(_askConcept()),
          ),
          PickField(
            label: '¿Desde cuándo?',
            leading: const LeadingIcon(AppIcons.calendar),
            value: capital(since),
            onTap: () => unawaited(_askDate()),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        keypad: AmountKeypad(
          digits: _digits,
          onChanged: (d) => setState(() => _digits = d),
        ),
        action: AppButton(
          label: 'Anotar deuda',
          loading: busy,
          loadingLabel: 'Anotando…',
          onPressed: _save,
        ),
      ),
    );
  }
}
