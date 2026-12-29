import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/business/presentation/widgets/check_first.dart';
import 'package:inti/features/business/presentation/widgets/client_field.dart';
import 'package:inti/features/business/presentation/widgets/due_field.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';

/// Plazos a un toque, en días.
const _terms = [0, 8, 15, 30];
const _usualTerm = 30;

/// Los números de factura más largos llevan prefijo y consecutivo.
const _numberLength = 20;

/// Registrar una factura: a quién, qué, cuánto y para cuándo. Si ya se hizo por
/// fuera, también su número y su fecha.
class NewInvoicePage extends ConsumerStatefulWidget {
  const NewInvoicePage({super.key});

  @override
  ConsumerState<NewInvoicePage> createState() => _NewInvoicePageState();
}

class _NewInvoicePageState extends ConsumerState<NewInvoicePage>
    with BusyAction {
  final _client = TextEditingController();
  final _concept = TextEditingController();
  final _number = TextEditingController();
  final _conceptFocus = FocusNode();
  final _valueFocus = FocusNode();
  final _numberFocus = FocusNode();
  final _request = RequestKey();

  /// El último envío que se intentó.
  String? _sent;
  late DateTime _today = dateOnly(ref.read(nowProvider));
  late DateTime _madeOn = _today;
  late DateTime _due = daysAfter(_today, _usualTerm);
  int _base = 0;
  late final bool _usualIva = usuallyChargesIva(ref);
  late bool _iva = _usualIva;
  bool _tried = false;

  @override
  void dispose() {
    _client.dispose();
    _concept.dispose();
    _number.dispose();
    _conceptFocus.dispose();
    _valueFocus.dispose();
    _numberFocus.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _client.text.isNotEmpty ||
      _concept.text.isNotEmpty ||
      _number.text.isNotEmpty ||
      _base > 0 ||
      _iva != _usualIva ||
      _madeOn != _today ||
      daysBetween(_madeOn, _due) != _usualTerm;

  bool get _valid => isName(_client.text) && isName(_concept.text) && _base > 0;

  /// La que ya tiene el número escrito.
  Invoice? _repeated(List<Invoice> all) => invoiceNumbered(_number.text, all);

  /// "La de Café Origen S.A.S. por $1.071.000".
  static String _which(Invoice i) => '${i.client} por ${Cop.format(i.total)}';

  /// Dos facturas no llevan el mismo número: casi siempre es la misma, anotada
  /// dos veces. `true` si aun así se registra.
  Future<bool> _repeatOnPurpose(Invoice other) async {
    final keep = await checkFirst(
      context,
      title: '¿Otra factura con el número ${other.number}?',
      message:
          'Ya registraste una, de ${_which(other)}. Si es la misma, contaría '
          'dos veces en lo que te deben y en tu IVA.',
      fix: 'Cambiar el número',
      keep: 'Registrar otra con ese número',
    );
    if (keep == false && mounted) _numberFocus.requestFocus();
    return keep ?? false;
  }

  void _madeOnDay(DateTime day) => setState(() {
    _due = dueWhenMoved(_due, was: _madeOn, to: day, usual: _terms);
    _madeOn = day;
  });

  Future<void> _save() async {
    setState(() => _tried = true);
    if (!_valid) return revealErrors(context);
    final request = _request.of((
      _client.text,
      _concept.text,
      _number.text,
      _base,
      _iva,
      _madeOn,
      _due,
    ));
    // Al reintentar lo mismo, la que tiene ese número puede ser esta: quedó
    // guardada y se perdió la respuesta.
    if (request != _sent) {
      final other = _repeated(ref.read(invoicesProvider).value ?? const []);
      if (other != null && !await _repeatOnPurpose(other)) return;
      if (!mounted) return;
    }
    _sent = request;
    late final Invoice saved;
    final ok = await runBusy(
      () async => saved = await ref
          .read(invoicesRepositoryProvider)
          .create(
            client: _client.text,
            concept: _concept.text,
            number: _number.text,
            base: _base,
            chargesIva: _iva,
            issued: _madeOn,
            due: _due,
            requestId: request,
          ),
      failed: 'No pudimos registrar la factura. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(
      context,
      'Registramos ${saved.number} por ${Cop.format(saved.total)}',
    );
    context.finish();
  }

  @override
  Widget build(BuildContext context) {
    // Quedó abierta de un día para otro: "Hoy" es el de ahora.
    ref.listen(nowProvider, (_, now) {
      final untouched = _madeOn == _today;
      _today = dateOnly(now);
      if (untouched && _madeOn != _today) _madeOnDay(_today);
    });
    final repeated = _repeated(ref.watch(invoicesProvider).value ?? const []);
    final period = ivaPeriod(_madeOn);
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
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
          AppField(
            label: 'Número de tu factura (opcional)',
            hint: 'Ej. FE-1284',
            help:
                'Como sale en la que le diste a tu cliente. Si no lo pones, '
                'usamos uno de Inti.',
            controller: _number,
            focusNode: _numberFocus,
            maxLength: _numberLength,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
          ),
          if (repeated != null)
            Padding(
              padding: AppSpace.side,
              child: FieldMessage(
                warning:
                    'Ya tienes una con ese número: la de ${_which(repeated)}.',
              ),
            ),
          const SizedBox(height: AppSpace.lg),
          PastDayField(
            label: '¿Cuándo la hiciste?',
            verb: 'La hiciste el',
            value: _madeOn,
            today: _today,
            // Anotada tarde, su IVA no es de este bimestre.
            note: _iva && period.id != ivaPeriod(_today).id
                ? 'Su IVA va en el de ${period.label}.'
                : null,
            onChanged: _madeOnDay,
          ),
          const SizedBox(height: AppSpace.md),
          DueField(
            label: '¿Cuándo vence?',
            days: _terms,
            from: _madeOn,
            value: _due,
            today: _today,
            onChanged: (d) => setState(() => _due = d),
          ),
        ],
      ),
    );
  }
}
