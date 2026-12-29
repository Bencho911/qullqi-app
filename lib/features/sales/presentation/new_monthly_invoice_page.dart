import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/client_field.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/presentation/monthly_invoices_page.dart';

/// Días del mes y plazos a un toque.
const _days = [1, 5, 10, 15, 20, 25];
const _usualDay = 5;
const _terms = [8, 15, 30, 60];
const _usualTerm = 15;

/// Crear una factura mensual: se escribe una vez y se registra cada mes.
class NewInvoiceTemplatePage extends ConsumerStatefulWidget {
  const NewInvoiceTemplatePage({super.key});

  @override
  ConsumerState<NewInvoiceTemplatePage> createState() =>
      _NewInvoiceTemplatePageState();
}

class _NewInvoiceTemplatePageState extends ConsumerState<NewInvoiceTemplatePage>
    with BusyAction {
  final _client = TextEditingController();
  final _concept = TextEditingController();
  final _conceptFocus = FocusNode();
  final _valueFocus = FocusNode();
  final _request = RequestKey();
  int _base = 0;
  late final bool _usualIva = usuallyChargesIva(ref);
  late bool _iva = _usualIva;
  int _day = _usualDay;
  int _term = _usualTerm;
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
      _day != _usualDay ||
      _term != _usualTerm;

  bool get _valid => isName(_client.text) && isName(_concept.text) && _base > 0;

  Future<void> _save() async {
    setState(() => _tried = true);
    if (!_valid) return revealErrors(context);
    final ok = await runBusy(
      () => ref
          .read(invoiceTemplatesRepositoryProvider)
          .create(
            client: _client.text,
            concept: _concept.text,
            base: _base,
            chargesIva: _iva,
            dayOfMonth: _day,
            termDays: _term,
            requestId: _request.of((
              _client.text,
              _concept.text,
              _base,
              _iva,
              _day,
              _term,
            )),
          ),
      failed:
          'No pudimos crear la factura mensual. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(context, 'Creamos la factura mensual de ${_client.text.trim()}');
    context.finish();
  }

  @override
  Widget build(BuildContext context) {
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar esta factura mensual?',
      confirmLabel: 'Descartar factura mensual',
      child: AppPage(
        title: 'Crear factura mensual',
        subtitle: monthlyInvoicesNote,
        modal: true,
        footer: ActionBar(
          note: TotalNote(label: 'Cada mes', base: _base, withIva: _iva),
          primary: AppButton(
            label: 'Crear factura mensual',
            loading: busy,
            loadingLabel: 'Creando…',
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
            label: '¿Qué le cobras cada mes?',
            hint: 'Ej. Mantenimiento web',
            controller: _concept,
            focusNode: _conceptFocus,
            maxLength: conceptLength,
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
            initial: _base,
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
          const FieldLabel('¿Qué día del mes la registras?'),
          const SizedBox(height: AppSpace.xxs),
          ChoiceChips<int>(
            label: '¿Qué día del mes la registras?',
            options: [for (final d in _days) Choice(d, 'El $d')],
            selected: _day,
            onSelected: (d) => setState(() => _day = d),
          ),
          const SizedBox(height: AppSpace.md),
          const FieldLabel('¿Cuántos días tiene para pagarte?'),
          const SizedBox(height: AppSpace.xxs),
          ChoiceChips<int>(
            label: '¿Cuántos días tiene para pagarte?',
            options: [for (final d in _terms) Choice(d, '$d días')],
            selected: _term,
            onSelected: (d) => setState(() => _term = d),
          ),
        ],
      ),
    );
  }
}
