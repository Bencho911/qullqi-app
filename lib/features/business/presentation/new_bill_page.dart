import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/business/presentation/widgets/client_field.dart'
    show conceptLength, isName, nameLength;
import 'package:inti/features/business/presentation/widgets/due_field.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';

/// Plazos a un toque, en días.
const _terms = [0, 8, 15, 30];
const _usualTerm = 15;

/// Registrar un pago pendiente con un proveedor.
class NewBillPage extends ConsumerStatefulWidget {
  const NewBillPage({super.key});

  @override
  ConsumerState<NewBillPage> createState() => _NewBillPageState();
}

class _NewBillPageState extends ConsumerState<NewBillPage> with BusyAction {
  final _supplier = TextEditingController();
  final _concept = TextEditingController();
  final _conceptFocus = FocusNode();
  final _amountFocus = FocusNode();
  final _request = RequestKey();
  late DateTime _today = dateOnly(ref.read(nowProvider));
  late DateTime _boughtOn = _today;
  late DateTime _due = daysAfter(_today, _usualTerm);
  int _amount = 0;
  String _categoryId = Categories.other.id;
  bool _tried = false;

  @override
  void dispose() {
    _supplier.dispose();
    _concept.dispose();
    _conceptFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _supplier.text.isNotEmpty ||
      _concept.text.isNotEmpty ||
      _amount > 0 ||
      _categoryId != Categories.other.id ||
      _boughtOn != _today ||
      daysBetween(_boughtOn, _due) != _usualTerm;

  bool get _valid =>
      isName(_supplier.text) && isName(_concept.text) && _amount > 0;

  void _boughtOnDay(DateTime day) => setState(() {
    _due = dueWhenMoved(_due, was: _boughtOn, to: day, usual: _terms);
    _boughtOn = day;
  });

  Future<void> _pickCategory() async {
    final picked = await pickFromSheet<String>(
      context,
      title: '¿Qué tipo de gasto es?',
      selected: _categoryId,
      options: [
        for (final c in Categories.pickable)
          PickOption(value: c.id, title: c.name, leading: CategoryIcon(c)),
      ],
    );
    if (picked != null) setState(() => _categoryId = picked);
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (!_valid) return revealErrors(context);
    final ok = await runBusy(
      () => ref
          .read(billsRepositoryProvider)
          .create(
            supplier: _supplier.text,
            concept: _concept.text,
            amount: _amount,
            boughtOn: _boughtOn,
            due: _due,
            categoryId: _categoryId,
            requestId: _request.of((
              _supplier.text,
              _concept.text,
              _amount,
              _boughtOn,
              _due,
              _categoryId,
            )),
          ),
      failed: 'No pudimos registrar el pago. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(
      context,
      'Registramos que le debes ${Cop.format(_amount)} a '
      '${_supplier.text.trim()}',
    );
    context.finish();
  }

  @override
  Widget build(BuildContext context) {
    // Quedó abierta de un día para otro: "Hoy" es el de ahora.
    ref.listen(nowProvider, (_, now) {
      final untouched = _boughtOn == _today;
      _today = dateOnly(now);
      if (untouched && _boughtOn != _today) _boughtOnDay(_today);
    });
    final category = Categories.byId(_categoryId);
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar este pago pendiente?',
      confirmLabel: 'Descartar pago pendiente',
      child: AppPage(
        title: 'Registrar pago pendiente',
        subtitle:
            'Lo que le debes a un proveedor. Lo restamos de tu disponible si '
            'vence en los próximos 30 días.',
        modal: true,
        footer: ActionBar(
          primary: AppButton(
            label: 'Registrar pago pendiente',
            loading: busy,
            loadingLabel: 'Registrando…',
            onPressed: _save,
          ),
        ),
        children: [
          AppField(
            label: '¿A quién le debes?',
            hint: 'Ej. Papelería El Norte',
            controller: _supplier,
            autofocus: true,
            maxLength: nameLength,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            error: _tried && !isName(_supplier.text)
                ? 'Escribe el nombre del proveedor.'
                : null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _conceptFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          AppField(
            label: '¿Qué le compraste?',
            hint: 'Ej. Insumos de oficina',
            controller: _concept,
            focusNode: _conceptFocus,
            maxLength: conceptLength,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            error: _tried && !isName(_concept.text)
                ? 'Escribe qué le compraste.'
                : null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _amountFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Cuánto le debes?',
            initial: _amount,
            focusNode: _amountFocus,
            textInputAction: TextInputAction.done,
            error: _tried && _amount <= 0 ? 'Escribe cuánto le debes.' : null,
            onChanged: (v) => setState(() => _amount = v ?? 0),
          ),
          const SizedBox(height: AppSpace.lg),
          PastDayField(
            label: '¿Cuándo le compraste?',
            verb: 'Le compraste el',
            value: _boughtOn,
            today: _today,
            onChanged: _boughtOnDay,
          ),
          const SizedBox(height: AppSpace.md),
          DueField(
            label: '¿Cuándo vence?',
            days: _terms,
            from: _boughtOn,
            value: _due,
            today: _today,
            onChanged: (d) => setState(() => _due = d),
          ),
          const SizedBox(height: AppSpace.md),
          PickField(
            label: 'Tipo de gasto',
            value: category.name,
            leading: CategoryIcon(category),
            onTap: _pickCategory,
          ),
        ],
      ),
    );
  }
}
