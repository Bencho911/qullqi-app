import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/check_first.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';

/// Pide la cédula o el NIT con que se arma el calendario. "Ver mis fechas" las
/// muestra desde la primera, no desde donde había quedado la pantalla.
Future<void> askTaxDocument(BuildContext context) async {
  // Antes de abrir la hoja: quien la pide puede dejar de estar.
  final page = Scrollable.maybeOf(context);
  final duration = AppMotion.of(context, AppMotion.standard);
  final action = SheetAction('Ver mis fechas', busyLabel: 'Guardando…');
  final saved = await showFormSheet<bool>(
    context,
    title: 'Tu documento',
    action: action,
    builder: (_) => _DocumentForm(action),
  );
  if (!(saved ?? false) || page == null || !page.mounted) return;
  if (duration == Duration.zero) return page.position.jumpTo(0);
  await page.position.animateTo(0, duration: duration, curve: AppMotion.enter);
}

class _DocumentForm extends ConsumerStatefulWidget {
  const _DocumentForm(this.action);

  final SheetAction action;

  @override
  ConsumerState<_DocumentForm> createState() => _DocumentFormState();
}

class _DocumentFormState extends ConsumerState<_DocumentForm>
    with BusyAction<_DocumentForm> {
  late final TaxDocument? _saved = ref.read(taxDocumentProvider);

  /// El guardado, si está completo: de uno que se escribió en otro teléfono
  /// solo se saben los dos últimos números.
  late final String _whole = (_saved?.isValid ?? false) ? _saved!.number : '';
  late final _number = TextEditingController(text: _whole);
  late TaxDocumentType _type = _saved?.type ?? TaxDocumentType.cedula;
  final GlobalKey _field = GlobalKey();
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    widget.action.onPressed = _save;
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  bool get _isNit => _type == TaxDocumentType.nit;

  /// Lo escrito, sin el dígito de verificación si venía después de un guion.
  ({String number, int? check}) get _typed => readNit(_number.text);

  /// El último número del NIT parece el dígito de verificación. `null` si no.
  String? get _loose {
    final n = _typed.number;
    return _isNit && _typed.check == null && includesVerificationDigit(n)
        ? n[n.length - 1]
        : null;
  }

  String? get _error {
    final (:number, :check) = _typed;
    if (number.length < 5) return 'Escribe al menos 5 números.';
    return _isNit && check != null && check != verificationDigit(number)
        ? 'Revisa el NIT: con esos números, después del guion va el '
              '${verificationDigit(number)}.'
        : null;
  }

  void _write(String text) => setState(() {
    _number.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  });

  void _dropLast() =>
      _write(_typed.number.substring(0, _typed.number.length - 1));

  Future<void> _save() async {
    if (busy) return;
    setState(() => _tried = true);
    if (_error != null) return revealErrors(context);
    if (_loose case final digit?) {
      final keep = await checkFirst(
        context,
        title: '¿Tu NIT termina en $digit?',
        message:
            'Ese $digit parece el dígito de verificación, el que va después '
            'del guion. Con él, tus fechas saldrían corridas.',
        fix: 'Quitar el $digit',
        keep: 'Sí, mi NIT termina en $digit',
      );
      if (keep == null || !mounted) return;
      if (!keep) _dropLast();
    }
    final document = TaxDocument(type: _type, number: _typed.number);
    final ok = await widget.action.during(
      runBusy(
        () => ref.read(taxDocumentProvider.notifier).save(document),
        failed: 'No pudimos guardar tu documento. Intenta de nuevo.',
      ),
    );
    if (!ok || !mounted) return;
    showToast(context, 'Armamos tu calendario');
    context.finish(true);
  }

  Future<void> _remove(TaxDocument document) async {
    if (busy) return;
    final notifier = ref.read(taxDocumentProvider.notifier);
    final app = lastingContext(context);
    final ok = await widget.action.during(
      runBusy(
        notifier.clear,
        failed: 'No pudimos quitar tu documento. Sigue guardado.',
      ),
    );
    if (!ok || !mounted) return;
    showToast(
      context,
      'Quitamos tu documento',
      actionLabel: 'Deshacer',
      onAction: () => unawaited(
        runOrExplain(
          app,
          () => notifier.save(document),
          failed: 'No pudimos devolver tu documento. Escríbelo otra vez.',
        ),
      ),
    );
    context.finish();
  }

  /// Hay un número escrito que no es el guardado.
  bool get _dirty {
    final number = _typed.number;
    return number.isNotEmpty && (number != _whole || _type != _saved?.type);
  }

  /// Ayuda para escribirlo bien; con el NIT, el dígito para comprobarlo.
  String? get _help {
    if (!_isNit) return 'Sin puntos ni espacios.';
    final (:number, :check) = _typed;
    // Lo dice el aviso, con cómo arreglarlo.
    if (_loose != null) return null;
    if (number.length < nitLength) {
      return 'Como sale en tu RUT. El número que va después del guion es '
          'opcional.';
    }
    final digit = verificationDigit(number);
    return check == digit
        ? 'El dígito de verificación está bien.'
        : 'Dígito de verificación: $digit. Compáralo con el de tu RUT.';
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
        SectionNote(
          ref.watch(serverCopyProvider) == null
              ? 'Sus últimos números deciden qué día te toca cada fecha. Lo '
                    'guardamos solo en este teléfono.'
              : 'Sus dos últimos números deciden qué día te toca cada fecha. '
                    'Esos dos quedan en tu cuenta; el número completo, solo en '
                    'este teléfono.',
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
            onSelected: (t) {
              _type = t;
              // La cédula no lleva guion.
              _write(_isNit ? _number.text : _typed.number);
            },
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        AppField(
          key: _field,
          label: _isNit ? 'Número de NIT' : 'Número de cédula',
          controller: _number,
          autofocus: true,
          // Con signo, el teclado de números trae el guion.
          keyboardType: TextInputType.numberWithOptions(signed: _isNit),
          textInputAction: TextInputAction.done,
          // Pegado del RUT llega con puntos: se quitan solos.
          inputFormatters: [
            FilteringTextInputFormatter.allow(
              RegExp(_isNit ? '[0-9-]' : r'\d'),
            ),
            LengthLimitingTextInputFormatter(12),
          ],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => unawaited(_save()),
          help: _help,
          error: _tried ? _error : null,
        ),
        if (_loose case final digit?)
          _BelowField(
            field: _field,
            child: InlineNotice(
              live: true,
              tone: MessageTone.warning,
              title: 'El $digit parece el dígito de verificación',
              message:
                  'En tu RUT va después del guion y no cuenta para las '
                  'fechas.',
              actionLabel: 'Quitar el $digit',
              onAction: _dropLast,
            ),
          ),
        if (saved != null)
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.sm),
            child: AppButton.text(
              label: 'Quitar mi documento',
              expand: true,
              onPressed: () => unawaited(_remove(saved)),
            ),
          ),
      ],
    );
  }
}

/// Un aviso que sale debajo de [field] mientras se escribe. Al salir sube el
/// campo, para que se vean los dos: con el teclado abierto quedaría escondido
/// detrás del botón.
class _BelowField extends StatefulWidget {
  const _BelowField({required this.field, required this.child});

  final GlobalKey field;
  final Widget child;

  @override
  State<_BelowField> createState() => _BelowFieldState();
}

class _BelowFieldState extends State<_BelowField> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = widget.field.currentContext;
      if (!mounted || field == null) return;
      Scrollable.ensureVisible(
        field,
        duration: AppMotion.of(context, AppMotion.standard),
        curve: AppMotion.enter,
      );
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.sm),
    child: widget.child,
  );
}
