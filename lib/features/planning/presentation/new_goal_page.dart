import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/widgets/plan_header.dart';

/// Plazos sugeridos, en meses; `null` es sin fecha.
const _terms = <(int?, String)>[
  (3, '3 meses'),
  (6, '6 meses'),
  (12, '1 año'),
  (24, '2 años'),
  (null, 'Sin fecha'),
];

const int _defaultTerm = 6;

/// Crear una meta: para qué, cuánto y para cuándo.
class NewGoalPage extends ConsumerStatefulWidget {
  const NewGoalPage({super.key});

  @override
  ConsumerState<NewGoalPage> createState() => _NewGoalPageState();
}

class _NewGoalPageState extends ConsumerState<NewGoalPage>
    with BusyAction<NewGoalPage> {
  final _name = TextEditingController();
  final _targetFocus = FocusNode();
  final _request = RequestKey();
  int? _amount;
  int? _months = _defaultTerm;
  late final Ownership _startsAs = ref.read(scopeProvider) == Scope.business
      ? Ownership.business
      : Ownership.personal;
  late Ownership _ownership = _startsAs;
  bool _tried = false;

  bool get _nameMissing => _name.text.trim().length < 2;
  bool get _amountMissing => (_amount ?? 0) <= 0;

  DateTime? _deadline(DateTime now) =>
      _months == null ? null : DateTime(now.year, now.month + _months!);

  @override
  void dispose() {
    _name.dispose();
    _targetFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_nameMissing || _amountMissing) {
      revealErrors(context);
      return;
    }
    final name = _name.text.trim();
    final deadline = _deadline(ref.read(clockProvider)());
    Goal? made;
    final ok = await runBusy(() async {
      made = await ref
          .read(plansRepositoryProvider)
          .createGoal(
            name: name,
            target: _amount!,
            ownership: _ownership,
            deadline: deadline,
            requestId: _request.of((name, _amount, _ownership, deadline)),
          );
    }, failed: 'No pudimos crear la meta. Lo que escribiste sigue aquí.');
    if (!ok || !mounted) return;
    showToast(context, 'Creamos tu meta $name');
    context.finishTo(Routes.goal(made!.id));
  }

  @override
  Widget build(BuildContext context) {
    final deadline = _deadline(ref.watch(nowProvider));
    final perMonth = _months == null || _amountMissing
        ? null
        : (_amount! / _months!).ceil();
    return DiscardGuard(
      dirty:
          _name.text.trim().isNotEmpty ||
          _amount != null ||
          _months != _defaultTerm ||
          _ownership != _startsAs,
      busy: busy,
      title: '¿Descartar esta meta?',
      confirmLabel: 'Descartar meta',
      child: AppPage(
        title: 'Meta nueva',
        modal: true,
        footer: ActionBar(
          note: perMonth == null
              ? null
              : PlanNote(
                  'Separa ${Cop.format(perMonth)} al mes para llegar en '
                  '${Dates.monthYear(deadline!)}.',
                ),
          primary: AppButton(
            label: 'Crear meta',
            loading: busy,
            loadingLabel: 'Creando…',
            onPressed: _save,
          ),
        ),
        children: [
          AppField(
            label: '¿Para qué ahorras?',
            hint: 'Ej. un viaje',
            controller: _name,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _targetFocus.requestFocus(),
            onChanged: (_) => setState(() {}),
            error: _tried && _nameMissing
                ? 'Ponle un nombre de al menos 2 letras.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Cuánto necesitas?',
            initial: _amount,
            focusNode: _targetFocus,
            textInputAction: TextInputAction.done,
            onChanged: (v) => setState(() => _amount = v),
            error: _tried && _amountMissing
                ? 'Escribe cuánto necesitas.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
          const FieldLabel('¿Para cuándo?'),
          ChoiceChips<int?>(
            label: '¿Para cuándo?',
            options: [for (final (m, label) in _terms) Choice(m, label)],
            selected: _months,
            onSelected: (m) => setState(() => _months = m),
          ),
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
