import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/people_field.dart';

/// Crear un grupo: cómo se llama, qué es y con quién.
class NewGroupPage extends ConsumerStatefulWidget {
  const NewGroupPage({super.key});

  @override
  ConsumerState<NewGroupPage> createState() => _NewGroupPageState();
}

class _NewGroupPageState extends ConsumerState<NewGroupPage>
    with BusyAction<NewGroupPage> {
  final _name = TextEditingController();
  final _people = PeopleDraft();
  final _peopleFocus = FocusNode();
  final _request = RequestKey();
  GroupKind _kind = GroupKind.home;
  bool _tried = false;

  /// Cuántas personas caben, sin contarte a ti.
  static const int _maxOthers = 6;

  bool get _nameMissing => _name.text.trim().length < 2;

  @override
  void dispose() {
    _name.dispose();
    _people.dispose();
    _peopleFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_nameMissing || !_people.ready) return revealErrors(context);
    final name = _name.text.trim();
    final people = _people.names;
    late final SharedGroup group;
    final ok = await runBusy(() async {
      group = await ref
          .read(groupsRepositoryProvider)
          .createGroup(
            name: name,
            kind: _kind,
            otherMembers: people,
            requestId: _request.of((name, _kind, people.join('\n'))),
          );
    }, failed: 'No pudimos crear el grupo. Lo que escribiste sigue aquí.');
    if (!ok || !mounted) return;
    showToast(context, 'Creamos ${group.name}');
    context.finishTo(Routes.group(group.id));
  }

  @override
  Widget build(BuildContext context) {
    return DiscardGuard(
      dirty:
          _name.text.trim().isNotEmpty ||
          !_people.isEmpty ||
          _kind != GroupKind.home,
      busy: busy,
      title: '¿Descartar este grupo?',
      confirmLabel: 'Descartar grupo',
      child: AppPage(
        title: 'Grupo nuevo',
        modal: true,
        footer: ActionBar(
          primary: AppButton(
            label: 'Crear grupo',
            loading: busy,
            loadingLabel: 'Creando…',
            onPressed: _save,
          ),
        ),
        children: [
          AppField(
            label: '¿Cómo se llama?',
            hint: 'Ej. paseo a Melgar',
            controller: _name,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _peopleFocus.requestFocus(),
            error: _tried && _nameMissing
                ? 'Ponle un nombre de al menos 2 letras.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
          const FieldLabel('¿Qué es?'),
          ChoiceChips<GroupKind>(
            label: '¿Qué es?',
            options: [
              for (final k in GroupKind.values)
                Choice(k, k.label, icon: k.icon),
            ],
            selected: _kind,
            onSelected: (k) => setState(() => _kind = k),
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
            'El grupo vive solo en tu Inti: tú anotas los gastos de todos y '
            'nadie más los ve.',
            icon: AppIcons.hide,
          ),
        ],
      ),
    );
  }
}
