import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/debtors_sheet.dart';
import 'package:inti/features/sharing/presentation/widgets/people_field.dart';
import 'package:inti/features/sharing/presentation/widgets/split_result.dart';

/// Propinas sugeridas (porcentaje).
const _tips = [0, 10, 15];

/// Entre cuántas personas se puede dividir, contándote a ti.
const int _maxPeople = 12;

/// Con menos alto que esto, los datos van apretados y sin dibujo.
const double _tall = 740;

/// Dividir una cuenta: se escribe el valor y arriba se ve, al instante, cuánto
/// pone cada persona. Después se comparte o se anota quién te debe.
class SplitBillPage extends ConsumerStatefulWidget {
  const SplitBillPage({super.key});

  @override
  ConsumerState<SplitBillPage> createState() => _SplitBillPageState();
}

class _SplitBillPageState extends ConsumerState<SplitBillPage>
    with BusyAction<SplitBillPage> {
  String _digits = '';
  int _tip = 0;
  int _people = 2;
  final _names = PeopleDraft();
  final _concept = TextEditingController();
  final _request = RequestKey();
  bool _tried = false;

  /// Lo último que se compartió: eso ya no se pierde al salir.
  String? _shared;

  int get _amount => AmountInput.value(_digits);

  /// Nunca menos que quienes ya tienen nombre.
  int get _count => math.max(_people, _names.names.length + 1);

  BillSplit get _split =>
      BillSplit.of(bill: _amount, people: _count, tipPercent: _tip);

  String get _message => splitMessage(_split, tipPercent: _tip);

  @override
  void dispose() {
    _names.dispose();
    _concept.dispose();
    super.dispose();
  }

  void _setPeople(int n) {
    Haptics.select();
    setState(() => _people = n);
  }

  Future<void> _share() async {
    final message = _message;
    await shareText(
      context,
      ref,
      message,
      copied: 'Copiamos cuánto pone cada persona',
    );
    if (mounted) setState(() => _shared = message);
  }

  Future<void> _record() async {
    setState(() => _tried = true);
    if (_amount <= 0) return revealErrors(context);
    final save = await askDebtors(
      context,
      names: _names,
      concept: _concept,
      max: _maxPeople - 1,
      perPerson: () => _split.perPerson,
      // El cielo también cambia: más nombres, más personas.
      onChanged: () => setState(() {}),
    );
    if (!save || !mounted) return;

    final each = _split.perPerson;
    final names = _names.names;
    final concept = _concept.text.trim();
    final ok = await runBusy(
      // Todas en una sola solicitud: si falla no queda ninguna a medias, y
      // volver a intentar no las repite.
      () => ref.read(debtsRepositoryProvider).addAll([
        for (final person in names)
          DebtDraft(
            person: person,
            amount: each,
            direction: DebtDirection.theyOweMe,
            concept: concept.isEmpty ? 'Cuenta compartida' : concept,
          ),
      ], requestId: _request.of((each, concept, names.join('\n')))),
      failed: 'No pudimos anotar las deudas. Lo que escribiste sigue aquí.',
    );
    if (!ok || !mounted) return;
    showToast(
      context,
      names.length == 1
          ? 'Anotamos que ${names.first} te debe ${Cop.format(each)}'
          : 'Anotamos ${names.length} deudas de ${Cop.format(each)}',
    );
    context.finishTo(Routes.personDebts);
  }

  @override
  Widget build(BuildContext context) {
    final split = _split;
    final named = _names.names;
    final large = isLargeText(context);
    final tall = MediaQuery.sizeOf(context).height >= _tall;
    final error = _tried && _amount <= 0
        ? 'Escribe cuánto fue la cuenta.'
        : null;
    void share() => unawaited(_share());

    return DiscardGuard(
      dirty:
          (_amount > 0 ||
              _tip != 0 ||
              _people != 2 ||
              named.isNotEmpty ||
              _concept.text.trim().isNotEmpty) &&
          _shared != _message,
      busy: busy,
      title: '¿Salir sin anotar nada?',
      message: 'No queda guardado cuánto pone cada persona.',
      confirmLabel: 'Salir sin anotar',
      child: KeypadPage(
        title: 'Dividir una cuenta',
        // Con texto grande no caben dos cifras gigantes: el resultado va en la
        // frase de abajo, que ya es grande.
        amount: large
            ? AmountDisplay(
                label: '¿Cuánto fue la cuenta?',
                digits: _digits,
                error: error,
                note: 'Cada persona pone ${Cop.format(split.perPerson)}.',
              )
            : SplitResult(
                digits: _digits,
                split: split,
                names: named,
                error: error,
                drawn: tall,
                onShare: share,
              ),
        fields: [
          if (tall && !large) ...[
            const SizedBox(height: AppSpace.xs),
            const FieldLabel('Propina'),
          ],
          ChoiceChips<int>(
            label: 'Propina',
            // Con texto grande, en una sola fila: así se alcanza a ver que
            // abajo también se elige entre cuántos.
            scroll: large,
            options: [
              for (final t in _tips) Choice(t, t == 0 ? 'Sin propina' : '$t %'),
            ],
            selected: _tip,
            onSelected: (t) => setState(() => _tip = t),
          ),
          if (tall || large) const SizedBox(height: AppSpace.xs),
          _PeopleStepper(
            count: _count,
            onLess: _count > math.max(2, named.length + 1)
                ? () => _setPeople(_count - 1)
                : null,
            onMore: _count < _maxPeople ? () => _setPeople(_count + 1) : null,
          ),
          if (large && _amount > 0)
            Padding(
              padding: AppSpace.side.copyWith(top: AppSpace.xs),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ShareSplitChip(onTap: share),
              ),
            ),
        ],
        keypad: AmountKeypad(
          digits: _digits,
          onChanged: (d) => setState(() => _digits = d),
        ),
        action: AppButton(
          label: 'Anotar quién me debe',
          loading: busy,
          loadingLabel: 'Anotando…',
          onPressed: _record,
        ),
      ),
    );
  }
}

/// Entre cuántas personas, de a una.
class _PeopleStepper extends StatelessWidget {
  const _PeopleStepper({
    required this.count,
    required this.onLess,
    required this.onMore,
  });

  final int count;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: AppSpace.side,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '¿Entre cuántas personas?',
              style: AppTypography.label.copyWith(color: c.inkMuted),
            ),
          ),
          CircleButton(
            icon: AppIcons.remove,
            tooltip: 'Una persona menos',
            color: c.soft,
            onTap: onLess,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: AppSize.touch),
            child: Semantics(
              liveRegion: true,
              label: peopleCount(count),
              excludeSemantics: true,
              child: Text(
                '$count',
                textAlign: TextAlign.center,
                style: AppTypography.heading.copyWith(
                  color: c.ink,
                  fontFeatures: AppTypography.tabular,
                ),
              ),
            ),
          ),
          CircleButton(
            icon: AppIcons.add,
            tooltip: 'Una persona más',
            color: c.soft,
            onTap: onMore,
          ),
        ],
      ),
    );
  }
}
