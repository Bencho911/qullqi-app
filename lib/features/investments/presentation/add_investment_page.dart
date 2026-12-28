import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/presentation/investment_request.dart';
import 'package:inti/features/investments/presentation/widgets/maturity_field.dart';
import 'package:inti/features/investments/presentation/widgets/rate_field.dart';

/// Agregar una inversión a mano: cripto, una cooperativa o lo que no se
/// conecta. Su valor cambia cuando la persona lo actualiza.
///
/// Desde "Conectar un banco o fondo" ([InvestmentRequest]) empieza con lo que
/// ya se sabe y al guardar vuelve allá.
class AddInvestmentPage extends ConsumerStatefulWidget {
  const AddInvestmentPage({super.key});

  @override
  ConsumerState<AddInvestmentPage> createState() => _AddInvestmentPageState();
}

class _AddInvestmentPageState extends ConsumerState<AddInvestmentPage>
    with BusyAction {
  late final InvestmentRequest? _request = InvestmentRequest.of(context);
  final _key = RequestKey();
  late final InvestmentKind _firstKind = _request?.kind ?? InvestmentKind.cdt;
  late final Ownership _firstOwnership =
      _request?.ownership ??
      (ref.read(scopeProvider) == Scope.business
          ? Ownership.business
          : Ownership.personal);

  final _name = TextEditingController();
  late final _place = TextEditingController(text: _request?.place);
  final _rate = TextEditingController();
  final _placeFocus = FocusNode();
  final _investedFocus = FocusNode();
  final _valueFocus = FocusNode();
  final _rateFocus = FocusNode();
  late InvestmentKind _kind = _firstKind;
  late Ownership _ownership = _firstOwnership;
  int? _invested;
  int? _value;
  DateTime? _maturity;
  bool _tried = false;

  bool get _isCdt => _kind == InvestmentKind.cdt;

  @override
  void dispose() {
    _name.dispose();
    _place.dispose();
    _rate.dispose();
    _placeFocus.dispose();
    _investedFocus.dispose();
    _valueFocus.dispose();
    _rateFocus.dispose();
    super.dispose();
  }

  String? get _nameError => _name.text.trim().length < 2
      ? 'Ponle un nombre para reconocerla, por ejemplo «Bitcoin».'
      : null;

  String? get _investedError =>
      (_invested ?? 0) <= 0 ? 'Escribe cuánto pusiste.' : null;

  String? get _rateError => _isCdt ? rateError(_rate.text) : null;

  bool get _dirty =>
      _name.text.isNotEmpty ||
      _place.text != (_request?.place ?? '') ||
      _rate.text.isNotEmpty ||
      (_invested ?? 0) > 0 ||
      (_value ?? 0) > 0 ||
      _maturity != null ||
      _kind != _firstKind ||
      _ownership != _firstOwnership;

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_nameError != null || _investedError != null || _rateError != null) {
      return revealErrors(context);
    }
    final invested = _invested!;
    // Sin valor de hoy, se parte de lo que pusiste.
    final value = (_value ?? 0) > 0 ? _value! : invested;
    final maturity = _isCdt ? _maturity : null;
    final rate = _isCdt ? rateFrom(_rate.text) : null;
    late final Investment added;
    final ok = await runBusy(
      () async => added = await ref
          .read(investmentsRepositoryProvider)
          .addManual(
            name: _name.text,
            kind: _kind,
            institution: _place.text,
            invested: invested,
            value: value,
            ownership: _ownership,
            maturity: maturity,
            annualRate: rate,
            requestId: _key.of((
              _name.text,
              _kind,
              _place.text,
              invested,
              value,
              _ownership,
              maturity,
              rate,
            )),
          ),
      failed: 'No pudimos agregar la inversión. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(context, 'Agregamos ${added.name}');
    // La lista de bancos la abrió: ella se cierra y lleva al detalle.
    if (_request != null) return context.finish(added.id);
    context.finishTo(Routes.investment(added.id));
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowProvider);
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar esta inversión?',
      confirmLabel: 'Descartar inversión',
      child: AppPage(
        title: 'Inversión a mano',
        subtitle: 'Llevas tú el valor: cambia cuando lo actualices.',
        modal: true,
        footer: ActionBar(
          primary: AppButton(
            label: 'Agregar inversión',
            loading: busy,
            loadingLabel: 'Agregando…',
            onPressed: _save,
          ),
        ),
        children: [
          const FieldLabel('¿Qué tipo de inversión es?'),
          ChoiceChips<InvestmentKind>(
            label: '¿Qué tipo de inversión es?',
            options: [
              for (final k in InvestmentKind.values)
                Choice(k, k.label, icon: k.icon),
            ],
            selected: _kind,
            onSelected: (k) => setState(() => _kind = k),
          ),
          const SizedBox(height: AppSpace.md),
          AppField(
            label: '¿Cómo la llamas?',
            controller: _name,
            hint: switch (_kind) {
              InvestmentKind.cdt => 'Ej. CDT a 180 días',
              InvestmentKind.crypto => 'Ej. Bitcoin',
              _ => 'Ej. ${_kind.label}',
            },
            error: _tried ? _nameError : null,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _placeFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          AppField(
            label: '¿Dónde la tienes? (opcional)',
            controller: _place,
            focusNode: _placeFocus,
            hint: 'Ej. Confiar',
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _investedFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Cuánto pusiste?',
            initial: _invested,
            focusNode: _investedFocus,
            error: _tried ? _investedError : null,
            textInputAction: TextInputAction.next,
            onChanged: (v) => setState(() => _invested = v),
            onSubmitted: (_) => _valueFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Cuánto vale hoy? (opcional)',
            initial: _value,
            focusNode: _valueFocus,
            help: 'Si no sabes, usamos lo que pusiste.',
            textInputAction: _isCdt
                ? TextInputAction.next
                : TextInputAction.done,
            onChanged: (v) => setState(() => _value = v),
            onSubmitted: (_) =>
                _isCdt ? _rateFocus.requestFocus() : hideKeyboard(),
          ),
          if (_isCdt) ...[
            const SizedBox(height: AppSpace.lg),
            RateField(
              controller: _rate,
              focusNode: _rateFocus,
              error: _tried ? _rateError : null,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: AppSpace.lg),
            MaturityField(
              value: _maturity,
              now: now,
              onChanged: (d) => setState(() => _maturity = d),
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          OwnershipField(
            value: _ownership,
            onChanged: (o) => setState(() => _ownership = o),
          ),
        ],
      ),
    );
  }
}
