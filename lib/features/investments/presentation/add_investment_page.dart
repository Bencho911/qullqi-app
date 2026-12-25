import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// En cuántos meses vence un CDT; 0 es "no sé".
const List<int> _terms = [0, 1, 3, 6, 12];

String _termLabel(int months) => months == 0 ? 'No sé' : Dates.span(months);

/// El mismo día, [months] meses después; si ese mes es más corto, su último
/// día.
DateTime _inMonths(DateTime from, int months) {
  final last = DateTime(from.year, from.month + months + 1, 0);
  return DateTime(last.year, last.month, math.min(from.day, last.day));
}

/// Agregar una inversión a mano: cripto, una cooperativa o lo que no se
/// conecta. Su valor cambia cuando la persona lo actualiza.
class AddInvestmentPage extends ConsumerStatefulWidget {
  const AddInvestmentPage({super.key, this.place, this.kind, this.ownership});

  /// Lo que ya se sabe al llegar desde "Conectar un banco o fondo".
  final String? place;
  final InvestmentKind? kind;
  final Ownership? ownership;

  @override
  ConsumerState<AddInvestmentPage> createState() => _AddInvestmentPageState();
}

class _AddInvestmentPageState extends ConsumerState<AddInvestmentPage>
    with BusyAction {
  late final InvestmentKind _firstKind = widget.kind ?? InvestmentKind.cdt;
  late final Ownership _firstOwnership =
      widget.ownership ??
      (ref.read(scopeProvider) == Scope.business
          ? Ownership.business
          : Ownership.personal);

  final _name = TextEditingController();
  late final _place = TextEditingController(text: widget.place);
  final _rate = TextEditingController();
  final _placeFocus = FocusNode();
  final _investedFocus = FocusNode();
  final _valueFocus = FocusNode();
  final _rateFocus = FocusNode();
  late InvestmentKind _kind = _firstKind;
  late Ownership _ownership = _firstOwnership;
  int? _invested;
  int? _value;
  int _months = 0;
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

  /// La tasa como fracción (9,8 -> 0.098); `null` si no hay o no se entiende.
  double? get _rateValue {
    final v = double.tryParse(_rate.text.trim().replaceAll(',', '.'));
    return v == null || v <= 0 || v > 100 ? null : v / 100;
  }

  String? get _nameError => _name.text.trim().length < 2
      ? 'Ponle un nombre para reconocerla, por ejemplo "Bitcoin".'
      : null;

  String? get _investedError =>
      (_invested ?? 0) <= 0 ? 'Escribe cuánto pusiste.' : null;

  String? get _rateError =>
      _isCdt && _rate.text.trim().isNotEmpty && _rateValue == null
      ? 'Escribe un porcentaje entre 0 y 100, como 9,8.'
      : null;

  bool get _dirty =>
      _name.text.isNotEmpty ||
      _place.text != (widget.place ?? '') ||
      _rate.text.isNotEmpty ||
      (_invested ?? 0) > 0 ||
      (_value ?? 0) > 0 ||
      _months != 0 ||
      _kind != _firstKind ||
      _ownership != _firstOwnership;

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_nameError != null || _investedError != null || _rateError != null) {
      return revealErrors(context);
    }
    final now = ref.read(clockProvider)();
    Investment? added;
    final ok = await runBusy(
      () async => added = await ref
          .read(investmentsRepositoryProvider)
          .addManual(
            name: _name.text,
            kind: _kind,
            institution: _place.text,
            invested: _invested!,
            // Sin valor de hoy, se parte de lo que pusiste.
            value: (_value ?? 0) > 0 ? _value! : _invested!,
            ownership: _ownership,
            maturity: _isCdt && _months > 0 ? _inMonths(now, _months) : null,
            annualRate: _isCdt ? _rateValue : null,
          ),
      failed: 'No pudimos agregar la inversión. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(context, 'Agregamos ${added!.name}');
    context.pushReplacement(Routes.investment(added!.id));
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowProvider);
    return DiscardGuard(
      dirty: _dirty && !busy,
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
            focusNode: _investedFocus,
            error: _tried ? _investedError : null,
            textInputAction: TextInputAction.next,
            onChanged: (v) => setState(() => _invested = v),
            onSubmitted: (_) => _valueFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Cuánto vale hoy? (opcional)',
            focusNode: _valueFocus,
            help: 'Si no sabes, usamos lo que pusiste.',
            textInputAction: _isCdt
                ? TextInputAction.next
                : TextInputAction.done,
            onChanged: (v) => setState(() => _value = v),
            onSubmitted: (_) => _isCdt
                ? _rateFocus.requestFocus()
                : FocusScope.of(context).unfocus(),
          ),
          if (_isCdt) ...[
            const SizedBox(height: AppSpace.lg),
            AppField(
              label: '¿Qué porcentaje te paga al año? (opcional)',
              controller: _rate,
              focusNode: _rateFocus,
              hint: '9,8',
              suffix: const _PercentSign(),
              error: _tried ? _rateError : null,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                LengthLimitingTextInputFormatter(5),
              ],
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpace.lg),
            const FieldLabel('¿En cuánto tiempo vence?'),
            ChoiceChips<int>(
              label: '¿En cuánto tiempo vence?',
              options: [for (final m in _terms) Choice(m, _termLabel(m))],
              selected: _months,
              onSelected: (m) => setState(() => _months = m),
            ),
            if (_months > 0)
              Padding(
                padding: AppSpace.side,
                child: FieldMessage(
                  help:
                      'Vence el ${dayWithYear(_inMonths(now, _months), now)}.',
                ),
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

/// La pregunta ya dice "porcentaje": el signo es solo para la vista.
class _PercentSign extends StatelessWidget {
  const _PercentSign();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        '%',
        style: AppTypography.heading.copyWith(color: context.colors.inkMuted),
      ),
    ),
  );
}
