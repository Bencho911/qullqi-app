import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/business/presentation/widgets/client_field.dart';
import 'package:inti/features/business/presentation/widgets/due_field.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sales/presentation/widgets/quote_lines.dart';

/// Vigencias a un toque, en días.
const _terms = [8, 15, 30];
const _usualTerm = 15;

/// Productos o servicios por cotización.
const _maxLines = 20;

/// Crear una cotización: para quién, qué y cuánto, con el total siempre a la
/// vista.
class NewQuotePage extends ConsumerStatefulWidget {
  const NewQuotePage({super.key});

  @override
  ConsumerState<NewQuotePage> createState() => _NewQuotePageState();
}

class _NewQuotePageState extends ConsumerState<NewQuotePage> with BusyAction {
  final _client = TextEditingController();
  final _lines = [LineDraft()];
  final _request = RequestKey();
  late DateTime _today = dateOnly(ref.read(nowProvider));
  late DateTime _until = daysAfter(_today, _usualTerm);
  late final bool _usualIva = usuallyChargesIva(ref);
  late bool _iva = _usualIva;
  bool _sent = false;
  bool _tried = false;

  @override
  void dispose() {
    _client.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  int get _base => _lines.fold(0, (s, l) => s + l.amount);

  bool get _dirty =>
      _client.text.isNotEmpty ||
      _lines.length > 1 ||
      _lines.any((l) => !l.isBlank) ||
      _iva != _usualIva ||
      _sent ||
      daysBetween(_today, _until) != _usualTerm;

  /// Los que quedaron en blanco no estorban, si hay al menos uno escrito.
  bool _matters(LineDraft l) =>
      !l.isBlank || _lines.every((other) => other.isBlank);

  bool get _valid =>
      isName(_client.text) && _lines.where(_matters).every((l) => l.isComplete);

  void _add() => setState(() => _lines.add(LineDraft()));

  void _remove(LineDraft line) {
    // Un doble toque llega dos veces: la segunda ya no hay nada que quitar.
    if (!_lines.remove(line)) return;
    setState(() {});
    // Después del cuadro: sus campos todavía la usan al desmontarse.
    WidgetsBinding.instance.addPostFrameCallback((_) => line.dispose());
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (!_valid) return revealErrors(context);
    final lines = [
      for (final l in _lines)
        if (l.isComplete) l.toLine(),
    ];
    late final Quote quote;
    final ok = await runBusy(
      () async => quote = await ref
          .read(quotesRepositoryProvider)
          .create(
            client: _client.text,
            lines: lines,
            chargesIva: _iva,
            validDays: daysBetween(_today, _until),
            send: _sent,
            requestId: _request.of((
              _client.text,
              [
                for (final l in lines)
                  '${l.description}\n${l.quantity}\n${l.amount}',
              ].join('\n'),
              _iva,
              _until,
              _sent,
            )),
          ),
      failed: 'No pudimos crear la cotización. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(context, 'Creamos la cotización ${quote.number}');
    context.finishTo(Routes.quote(quote.id));
  }

  /// Quedó abierta de un día para otro: "15 días" se cuentan desde hoy.
  void _onToday(DateTime now) => setState(() {
    final term = daysBetween(_today, _until);
    _today = dateOnly(now);
    if (_terms.contains(term)) _until = daysAfter(_today, term);
  });

  @override
  Widget build(BuildContext context) {
    ref.listen(nowProvider, (_, now) => _onToday(now));
    return DiscardGuard(
      dirty: _dirty,
      busy: busy,
      title: '¿Descartar esta cotización?',
      confirmLabel: 'Descartar cotización',
      child: AppPage(
        title: 'Crear cotización',
        modal: true,
        footer: ActionBar(
          note: TotalNote(base: _base, withIva: _iva),
          primary: AppButton(
            label: 'Crear cotización',
            loading: busy,
            loadingLabel: 'Creando…',
            onPressed: _save,
          ),
        ),
        children: [
          ClientField(
            controller: _client,
            next: _lines.first.nameFocus,
            onChanged: () => setState(() {}),
            error: _tried && !isName(_client.text)
                ? 'Escribe el nombre de tu cliente.'
                : null,
          ),
          for (final (i, l) in _lines.indexed) ...[
            const SizedBox(height: AppSpace.xl),
            QuoteLineFields(
              key: ObjectKey(l),
              line: l,
              position: i + 1,
              autofocus: i > 0,
              showErrors: _tried && _matters(l),
              onChanged: () => setState(() {}),
              onRemove: _lines.length == 1 ? null : () => _remove(l),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          if (_lines.length < _maxLines)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                child: AppButton.text(
                  label: 'Agregar otro',
                  icon: AppIcons.add,
                  onPressed: _add,
                ),
              ),
            )
          else
            const SectionNote('Caben hasta $_maxLines en una cotización.'),
          const SizedBox(height: AppSpace.sm),
          IvaTile(
            value: _iva,
            base: _base,
            onChanged: (v) => setState(() => _iva = v),
          ),
          SwitchTile(
            title: 'Ya se la envié',
            subtitle: _sent
                ? 'Queda esperando respuesta.'
                : 'Si no, queda como borrador para que la compartas.',
            value: _sent,
            onChanged: (v) => setState(() => _sent = v),
          ),
          const SizedBox(height: AppSpace.md),
          DueField(
            label: '¿Hasta cuándo es válida?',
            days: _terms,
            value: _until,
            today: _today,
            verb: 'Es válida hasta el',
            onChanged: (d) => setState(() => _until = d),
          ),
        ],
      ),
    );
  }
}
