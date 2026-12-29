import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/business/presentation/widgets/client_field.dart'
    show conceptLength, isName;
import 'package:inti/features/business/presentation/widgets/due_field.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sales/presentation/payment_link_sheet.dart';

const _title = 'Crear enlace de pago';

/// Vigencias a un toque, en días.
const _terms = [3, 8, 15, 30];
const _usualTerm = 8;

/// Crear un enlace de pago, suelto o para una factura.
class NewPaymentLinkPage extends ConsumerWidget {
  const NewPaymentLinkPage({super.key, this.invoiceId});

  /// Factura que se cobra con el enlace (parte con su valor y su cliente).
  final String? invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (invoiceId == null) return const _LinkForm();
    final invoices = ref.watch(invoicesProvider);
    void retry() => ref.invalidate(invoicesProvider);
    // El valor viene de la factura: sin ella no hay con qué llenarlo.
    if (invoices.failed) {
      return AppPage.sky(
        title: _title,
        modal: true,
        header: const SizedBox.shrink(),
        children: [
          LoadError(
            what: 'la factura',
            retrying: invoices.isLoading,
            onRetry: retry,
          ),
        ],
      );
    }
    if (!invoices.hasValue) {
      return AppPage(
        title: _title,
        modal: true,
        children: [LoadingRows(what: 'la factura', count: 2, onRetry: retry)],
      );
    }
    return _LinkForm(
      invoice: invoices.requireValue
          .where((i) => i.id == invoiceId)
          .firstOrNull,
    );
  }
}

class _LinkForm extends ConsumerStatefulWidget {
  const _LinkForm({this.invoice});

  final Invoice? invoice;

  @override
  ConsumerState<_LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends ConsumerState<_LinkForm> with BusyAction {
  late final Invoice? _invoice = widget.invoice;

  /// Lo va a leer el cliente: sin el número de Inti, que en su factura no está.
  late final String _firstConcept = switch (_invoice) {
    null => '',
    Invoice(:final concept?, ownNumber: false) => concept,
    final i => i.ownNumber ? 'Factura ${i.number}' : 'Factura',
  };
  late final int _firstAmount = _invoice?.total ?? 0;
  late final _concept = TextEditingController(text: _firstConcept);
  final _amountFocus = FocusNode();
  final _request = RequestKey();
  late int _amount = _firstAmount;
  late DateTime _today = dateOnly(ref.read(nowProvider));
  late DateTime _until = daysAfter(_today, _usualTerm);
  bool _tried = false;

  @override
  void dispose() {
    _concept.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _concept.text != _firstConcept ||
      _amount != _firstAmount ||
      daysBetween(_today, _until) != _usualTerm;

  Future<void> _save(BuildContext button) async {
    setState(() => _tried = true);
    if (!isName(_concept.text) || _amount <= 0) return revealErrors(context);
    late final PaymentLink link;
    final ok = await runBusy(
      () async => link = await ref
          .read(paymentLinksRepositoryProvider)
          .create(
            concept: _concept.text,
            amount: _amount,
            validDays: daysBetween(_today, _until),
            client: _invoice?.client,
            invoiceId: _invoice?.id,
            requestId: _request.of((_concept.text, _amount, _until)),
          ),
      failed: 'No pudimos crear el enlace. Lo que escribiste sigue aquí.',
    );
    if (!ok || !button.mounted) return;
    await shareText(
      button,
      ref,
      paymentLinkText(link),
      copied: 'Creamos el enlace y lo copiamos',
    );
    if (mounted) context.finish();
  }

  /// Quedó abierta de un día para otro: "8 días" se cuentan desde hoy.
  void _onToday(DateTime now) => setState(() {
    final term = daysBetween(_today, _until);
    _today = dateOnly(now);
    if (_terms.contains(term)) _until = daysAfter(_today, term);
  });

  @override
  Widget build(BuildContext context) {
    ref.listen(nowProvider, (_, now) => _onToday(now));
    final i = _invoice;
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar este enlace?',
      confirmLabel: 'Descartar enlace',
      child: AppPage(
        title: _title,
        subtitle: i == null
            ? 'Para que tu cliente tenga a la mano qué te paga y cuánto.'
            : 'Con el valor de la factura ${i.number} de ${i.client}',
        modal: true,
        footer: ActionBar(
          primary: Builder(
            builder: (button) => AppButton(
              label: 'Crear y compartir enlace',
              icon: AppIcons.share,
              loading: busy,
              loadingLabel: 'Creando…',
              onPressed: () => _save(button),
            ),
          ),
        ),
        children: [
          AppField(
            label: '¿Qué te van a pagar?',
            hint: 'Ej. Anticipo del sitio web',
            controller: _concept,
            autofocus: i == null,
            maxLength: conceptLength,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            error: _tried && !isName(_concept.text)
                ? 'Escribe qué te va a pagar tu cliente.'
                : null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _amountFocus.requestFocus(),
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Cuánto?',
            initial: _firstAmount,
            focusNode: _amountFocus,
            textInputAction: TextInputAction.done,
            error: _tried && _amount <= 0 ? 'Escribe cuánto es.' : null,
            onChanged: (v) => setState(() => _amount = v ?? 0),
          ),
          const SizedBox(height: AppSpace.lg),
          DueField(
            label: '¿Hasta cuándo sirve?',
            days: _terms,
            value: _until,
            today: _today,
            verb: 'Sirve hasta el',
            onChanged: (d) => setState(() => _until = d),
          ),
          const SizedBox(height: AppSpace.lg),
          const TrustNote(
            '$paymentLinksNotYet. Tu cliente te paga como siempre.',
            icon: AppIcons.info,
          ),
        ],
      ),
    );
  }
}
