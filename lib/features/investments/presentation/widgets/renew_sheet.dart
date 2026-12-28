import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/presentation/widgets/maturity_field.dart';
import 'package:inti/features/investments/presentation/widgets/rate_field.dart';

/// "Lo renové": hasta cuándo va el CDT [investment] y con cuánto empezó el
/// nuevo plazo. Al guardarlo se puede deshacer.
Future<void> renewInvestment(BuildContext context, Investment investment) {
  final form = GlobalKey<_RenewFormState>();
  final saving = ValueNotifier(false);
  return showFormSheet<void>(
    context,
    title: '¿Cómo quedó ${investment.name}?',
    guarded: true,
    form: (_) => _RenewForm(investment, saving: saving, key: form),
    action: (_) => ValueListenableBuilder(
      valueListenable: saving,
      builder: (_, busy, _) => AppButton(
        label: 'Guardar renovación',
        loading: busy,
        loadingLabel: 'Guardando…',
        onPressed: () => form.currentState?.save(),
      ),
    ),
  );
}

class _RenewForm extends ConsumerStatefulWidget {
  const _RenewForm(this.investment, {required this.saving, super.key});

  final Investment investment;

  /// Se está guardando: lo muestra el botón, que va fuera del formulario.
  final ValueNotifier<bool> saving;

  @override
  ConsumerState<_RenewForm> createState() => _RenewFormState();
}

class _RenewFormState extends ConsumerState<_RenewForm> with BusyAction {
  Investment get i => widget.investment;

  late final _rate = TextEditingController(text: rateText(i.annualRate));
  late final String _firstRate = _rate.text;
  final _addedFocus = FocusNode();
  DateTime? _until;
  late int? _value = i.value;

  /// Le puso más plata al renovarlo: hay que saber cuánta, o parecería que la
  /// ganó.
  bool _addsMoney = false;
  int? _added;
  bool _tried = false;

  @override
  void dispose() {
    _rate.dispose();
    _addedFocus.dispose();
    super.dispose();
  }

  int get _worth => _value ?? 0;
  int get _new => _addsMoney ? _added ?? 0 : 0;

  String? get _untilError =>
      _until == null ? 'Elige hasta cuándo va ahora.' : null;

  String? get _valueError =>
      _worth <= 0 ? 'Escribe con cuánto se renovó.' : null;

  String? get _addedError => !_addsMoney
      ? null
      : _new <= 0
      ? 'Escribe cuánta plata nueva pusiste.'
      : _new >= _worth
      ? 'Tiene que ser menos que los ${Cop.format(_worth)} de la renovación.'
      : null;

  bool get _dirty =>
      _until != null ||
      _value != i.value ||
      _addsMoney ||
      _rate.text != _firstRate;

  /// Cómo queda con lo escrito hasta ahora.
  Investment _renewed(DateTime until) => i.renewed(
    until: until,
    value: _worth,
    added: _new,
    now: ref.read(clockProvider)(),
    annualRate: rateFrom(_rate.text),
  );

  Future<void> save() async {
    setState(() => _tried = true);
    final errors = [
      _untilError,
      _valueError,
      _addedError,
      rateError(_rate.text),
    ];
    if (errors.any((e) => e != null)) return revealErrors(context);
    final repo = ref.read(investmentsRepositoryProvider);
    final now = ref.read(clockProvider)();
    final after = _renewed(_until!);
    final saving = widget.saving..value = true;
    final ok = await runBusy(
      () => repo.update(after),
      failed: 'No pudimos guardar la renovación. Lo que escribiste sigue aquí.',
    );
    saving.value = false;
    if (!ok || !mounted) return;
    showUndo(
      context,
      // La renovación la hizo la persona en su banco: aquí solo se guarda.
      'Guardamos la renovación de ${i.name} hasta el '
      '${Dates.day(after.maturity!, now)}',
      undo: () => repo.update(i),
      undone: '${i.name} quedó como estaba',
    );
    context.finish();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowProvider);
    final gain = _worth <= 0 || _addedError != null
        ? null
        : _renewed(_until ?? now).gain;
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar la renovación?',
      confirmLabel: 'Descartar renovación',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.xs),
          MaturityField(
            label: '¿Hasta cuándo va ahora?',
            value: _until,
            now: now,
            // El plazo nuevo corre desde que se acabó el anterior.
            from: i.maturity,
            canSkip: false,
            error: _tried ? _untilError : null,
            onChanged: (d) => setState(() => _until = d),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Con cuánto se renovó?',
            initial: i.value,
            // Lo que va a contar como ganado, para ver que está bien.
            help: gain == null
                ? null
                : gain > 0
                ? 'Ganaste ${Cop.format(gain)} desde que lo abriste.'
                : 'Lo que gane se cuenta desde ahora.',
            error: _tried ? _valueError : null,
            textInputAction: TextInputAction.done,
            onChanged: (v) => setState(() => _value = v),
          ),
          const SizedBox(height: AppSpace.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: AppSpace.side,
              child: AppChip(
                label: 'Le puse plata nueva',
                selected: _addsMoney,
                onTap: () {
                  Haptics.select();
                  setState(() => _addsMoney = !_addsMoney);
                  if (_addsMoney) _addedFocus.requestFocus();
                },
              ),
            ),
          ),
          if (_addsMoney) ...[
            const SizedBox(height: AppSpace.sm),
            MoneyField(
              label: '¿Cuánta plata nueva?',
              focusNode: _addedFocus,
              error: _tried ? _addedError : null,
              textInputAction: TextInputAction.done,
              onChanged: (v) => setState(() => _added = v),
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          RateField(
            controller: _rate,
            error: _tried ? rateError(_rate.text) : null,
            onChanged: () => setState(() {}),
          ),
        ],
      ),
    );
  }
}
