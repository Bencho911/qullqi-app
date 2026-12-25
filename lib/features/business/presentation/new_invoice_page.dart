import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/presentation/widgets/client_field.dart';
import 'package:inti/features/business/presentation/widgets/due_field.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';

/// Plazos a un toque, en días.
const _terms = [0, 8, 15, 30];
const _usualTerm = 30;

/// Registrar una factura: a quién, qué, cuánto y para cuándo.
class NewInvoicePage extends ConsumerStatefulWidget {
  const NewInvoicePage({super.key});

  @override
  ConsumerState<NewInvoicePage> createState() => _NewInvoicePageState();
}

class _NewInvoicePageState extends ConsumerState<NewInvoicePage>
    with BusyAction {
  final _client = TextEditingController();
  final _concept = TextEditingController();
  final _conceptFocus = FocusNode();
  final _valueFocus = FocusNode();
  late final DateTime _today = dateOnly(ref.read(nowProvider));
  late DateTime _due = _today.add(const Duration(days: _usualTerm));
  int _base = 0;
  late final bool _usualIva = usuallyChargesIva(ref);
  late bool _iva = _usualIva;
  bool _tried = false;

  @override
  void dispose() {
    _client.dispose();
    _concept.dispose();
    _conceptFocus.dispose();
    _valueFocus.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _client.text.isNotEmpty ||
      _concept.text.isNotEmpty ||
      _base > 0 ||
      _iva != _usualIva ||
      daysBetween(_today, _due) != _usualTerm;

  bool get _valid => isName(_client.text) && isName(_concept.text) && _base > 0;

  Future<void> _save() async {
    setState(() => _tried = true);
    if (!_valid) return revealErrors(context);
    late final Invoice saved;
    final ok = await runBusy(
      () async => saved = await ref
          .read(invoicesRepositoryProvider)
          .create(
            client: _client.text,
            concept: _concept.text,
            base: _base,
            chargesIva: _iva,
            due: _due,
          ),
      failed: 'No pudimos registrar la factura. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(
      context,
      'Registramos ${saved.number} por ${Cop.format(saved.total)}',
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return DiscardGuard(
      dirty: _dirty && !busy,
      title: '¿Descartar esta factura?',
      confirmLabel: 'Descartar factura',
      child: AppPage(
        title: 'Registrar factura',
        subtitle:
            'Queda anotada en Inti. No se emite ante la DIAN ni le llega a tu '
            'cliente.',
        modal: true,
        footer: ActionBar(
          note: TotalNote(label: 'Te van a deber', base: _base, withIva: _iva),
          primary: AppButton(
            label: 'Registrar factura',
            loading: busy,
            loadingLabel: 'Registrando…',
            onPressed: _save,
          ),
        ),
        children: [
          ClientField(
            controller: _client,
            next: _conceptFocus,
            onChanged: () => setState(() {}),
            error: _tried && !isName(_client.text)
                ? 'Escribe el nombre de tu cliente.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
          AppField(
            label: '¿Qué le cobras?',
            hint: 'Ej. Diseño de marca',
            controller: _concept,
            focusNode: _conceptFocus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            error: _tried && !isName(_concept.text)
                ? 'Escribe qué le cobras.'
                : null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _valueFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: _iva ? 'Valor antes de IVA' : 'Valor',
            focusNode: _valueFocus,
            textInputAction: TextInputAction.done,
            error: _tried && _base <= 0 ? 'Escribe cuánto le cobras.' : null,
            onChanged: (v) => setState(() => _base = v ?? 0),
          ),
          const SizedBox(height: AppSpace.xs),
          IvaTile(
            value: _iva,
            base: _base,
            onChanged: (v) => setState(() => _iva = v),
          ),
          const SizedBox(height: AppSpace.md),
          DueField(
            label: '¿Cuándo vence?',
            days: _terms,
            value: _due,
            today: _today,
            onChanged: (d) => setState(() => _due = d),
          ),
        ],
      ),
    );
  }
}
