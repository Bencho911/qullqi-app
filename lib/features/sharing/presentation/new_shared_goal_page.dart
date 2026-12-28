import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/people_field.dart';

/// Crear una meta compartida: para qué, cuánto y con quién.
class NewSharedGoalPage extends ConsumerStatefulWidget {
  const NewSharedGoalPage({super.key});

  @override
  ConsumerState<NewSharedGoalPage> createState() => _NewSharedGoalPageState();
}

class _NewSharedGoalPageState extends ConsumerState<NewSharedGoalPage>
    with BusyAction<NewSharedGoalPage> {
  final _name = TextEditingController();
  final _people = PeopleDraft();
  final _targetFocus = FocusNode();
  final _peopleFocus = FocusNode();
  final _request = RequestKey();
  int? _target;
  bool _tried = false;

  /// Cuántas personas caben, sin contarte a ti.
  static const int _maxOthers = 5;

  bool get _nameMissing => _name.text.trim().length < 2;
  bool get _targetMissing => (_target ?? 0) <= 0;

  @override
  void dispose() {
    _name.dispose();
    _people.dispose();
    _targetFocus.dispose();
    _peopleFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_nameMissing || _targetMissing || !_people.ready) {
      return revealErrors(context);
    }
    final name = _name.text.trim();
    final target = _target!;
    final people = _people.names;
    late final SharedGoal goal;
    final ok = await runBusy(() async {
      goal = await ref
          .read(sharedGoalsRepositoryProvider)
          .create(
            name: name,
            target: target,
            otherMembers: people,
            requestId: _request.of((name, target, people.join('\n'))),
          );
    }, failed: 'No pudimos crear la meta. Lo que escribiste sigue aquí.');
    if (!ok || !mounted) return;
    showToast(context, 'Creamos ${goal.name}');
    context.finishTo(Routes.sharedGoal(goal.id));
  }

  @override
  Widget build(BuildContext context) {
    final people = _people.names.length + 1;
    final each = _targetMissing || people == 1
        ? null
        : (_target! / people).ceil();
    return DiscardGuard(
      dirty:
          _name.text.trim().isNotEmpty || _target != null || !_people.isEmpty,
      busy: busy,
      title: '¿Descartar esta meta?',
      confirmLabel: 'Descartar meta',
      child: AppPage(
        title: 'Meta compartida nueva',
        modal: true,
        footer: ActionBar(
          note: each == null
              ? null
              : Text(
                  'Por partes iguales, cada persona separa '
                  '${Cop.format(each)}.',
                  semanticsLabel:
                      'Por partes iguales, cada persona separa '
                      '${Cop.spoken(each)}.',
                  style: AppTypography.small.copyWith(
                    color: context.colors.inkMuted,
                  ),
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
            label: '¿Para qué ahorran?',
            hint: 'Ej. regalo de bodas',
            controller: _name,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _targetFocus.requestFocus(),
            error: _tried && _nameMissing
                ? 'Ponle un nombre de al menos 2 letras.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
          MoneyField(
            label: '¿Cuánto necesitan?',
            initial: _target,
            focusNode: _targetFocus,
            textInputAction: TextInputAction.next,
            onChanged: (v) => setState(() => _target = v),
            onSubmitted: (_) => _peopleFocus.requestFocus(),
            error: _tried && _targetMissing
                ? 'Escribe cuánto necesitan.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
          PeopleField(
            draft: _people,
            max: _maxOthers,
            focusNode: _peopleFocus,
            help: 'Tú ya estás. Puedes agregar a varias.',
            onChanged: () => setState(() {}),
            error: _tried ? _people.missing : null,
          ),
          const SizedBox(height: AppSpace.lg),
          const TrustNote(
            'Por ahora la meta solo se ve en tu Inti: tú anotas lo que pone '
            'cada persona.',
            icon: AppIcons.hide,
          ),
        ],
      ),
    );
  }
}
