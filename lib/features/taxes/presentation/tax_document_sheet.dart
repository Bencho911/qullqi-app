import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';

/// Pide la cédula o el NIT con que se arma el calendario.
Future<void> askTaxDocument(BuildContext context) => showAppSheet<void>(
  context,
  title: 'Tu documento',
  guarded: true,
  builder: (context) => const _DocumentForm(),
);

class _DocumentForm extends ConsumerStatefulWidget {
  const _DocumentForm();

  @override
  ConsumerState<_DocumentForm> createState() => _DocumentFormState();
}

class _DocumentFormState extends ConsumerState<_DocumentForm>
    with BusyAction<_DocumentForm> {
  late final TaxDocument? _saved = ref.read(taxDocumentProvider);
  late final _number = TextEditingController(text: _saved?.number ?? '');
  late TaxDocumentType _type = _saved?.type ?? TaxDocumentType.cedula;
  bool _tried = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    final document = TaxDocument(type: _type, number: _number.text);
    if (!document.isValid) {
      revealErrors(context);
      return;
    }
    final ok = await runBusy(
      () => ref.read(taxDocumentProvider.notifier).save(document),
      failed: 'No pudimos guardar tu documento. Intenta de nuevo.',
    );
    if (!ok || !mounted) return;
    showToast(context, 'Armamos tu calendario');
    context.finish();
  }

  void _remove(TaxDocument document) {
    final notifier = ref.read(taxDocumentProvider.notifier);
    unawaited(notifier.clear());
    showToast(
      context,
      'Quitamos tu documento',
      actionLabel: 'Deshacer',
      onAction: () => unawaited(notifier.save(document)),
    );
    context.finish();
  }

  /// Hay un número escrito que no es el guardado.
  bool get _dirty {
    final saved = _saved;
    return _number.text.isNotEmpty &&
        (saved == null || _number.text != saved.number || _type != saved.type);
  }

  /// Ayuda para escribirlo bien; con el NIT, el dígito para comprobarlo.
  String get _help {
    final n = _number.text;
    if (_type == TaxDocumentType.cedula) return 'Sin puntos ni espacios.';
    if (includesVerificationDigit(n)) {
      return 'Parece que el último número es el dígito de verificación. Si es '
          'así, quítalo.';
    }
    if (n.length >= nitLength) {
      return 'Dígito de verificación: ${verificationDigit(n)}. Compáralo con '
          'el de tu RUT.';
    }
    return 'Solo los 9 primeros números: el que va después del guion no hace '
        'falta.';
  }

  @override
  Widget build(BuildContext context) => DiscardGuard(
    dirty: _dirty,
    busy: busy,
    title: _saved == null
        ? '¿Descartar este documento?'
        : '¿Descartar el cambio?',
    confirmLabel: _saved == null ? 'Descartar documento' : 'Descartar cambio',
    child: _form(),
  );

  Widget _form() {
    final saved = _saved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionNote(
          'Sus últimos números deciden qué día te toca cada fecha. Lo '
          'guardamos solo en este teléfono.',
        ),
        const SizedBox(height: AppSpace.sm),
        Padding(
          padding: AppSpace.side,
          child: Segmented<TaxDocumentType>(
            label: 'Tipo de documento',
            options: [
              for (final t in TaxDocumentType.values) Choice(t, t.label),
            ],
            selected: _type,
            onSelected: (t) => setState(() => _type = t),
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        AppField(
          label: _type == TaxDocumentType.cedula
              ? 'Número de cédula'
              : 'NIT, sin el dígito de verificación',
          controller: _number,
          autofocus: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(12),
          ],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => unawaited(_save()),
          help: _help,
          error: _tried && _number.text.length < 5
              ? 'Escribe al menos 5 números.'
              : null,
        ),
        const SizedBox(height: AppSpace.lg),
        Padding(
          padding: AppSpace.side,
          child: AppButton(
            label: 'Ver mis fechas',
            loading: busy,
            loadingLabel: 'Guardando…',
            onPressed: _save,
          ),
        ),
        if (saved != null)
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xs),
            child: AppButton.text(
              label: 'Quitar mi documento',
              expand: true,
              onPressed: () => _remove(saved),
            ),
          ),
      ],
    );
  }
}
