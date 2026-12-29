import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';
import 'package:inti/features/sharing/presentation/widgets/sheet_parts.dart';

// Las hojas del detalle de un grupo. Solo preguntan y devuelven lo elegido: lo
// que se guarda lo hace la pantalla, que sigue ahí si algo falla.

// ---------------------------------------------------------------------------
// Quedar a mano
// ---------------------------------------------------------------------------

enum TransferChoice { paid, remind }

/// Un pago que falta: anotarlo o recordarlo. Muestra cómo va a quedar antes de
/// guardarlo.
Future<TransferChoice?> showTransferSheet(
  BuildContext context,
  GroupAccount a,
  Transfer t,
) {
  final from = a.person(t.from);
  final to = a.person(t.to);
  return showAppSheet<TransferChoice>(
    context,
    title: owesLine(from, to, t.amount),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetText(
          'La plata la pasan entre ustedes. En ${a.group.name} queda anotado '
          'así:',
        ),
        ColoredBox(
          color: context.colors.soft,
          child: RowTile(
            leading: LeadingIcon(
              AppIcons.debt,
              tint: Tint(context.colors.ink, context.colors.surface),
            ),
            title: paidBackLine(from, to),
            subtitle: 'Hoy',
            value: MoneyText(t.amount, animate: false),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        SheetButtons(
          children: [
            AppButton(
              label: to.isMe
                  ? 'Ya me pagó'
                  : from.isMe
                  ? 'Ya le pagué'
                  : 'Ya le pagó',
              onPressed: () => closeWith(context, TransferChoice.paid),
            ),
            if (to.isMe)
              AppButton.secondary(
                label: 'Recordarle',
                icon: AppIcons.share,
                onPressed: () => closeWith(context, TransferChoice.remind),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Varios pagos a la vez: se marcan los que ya se hicieron. Devuelve los
/// marcados.
Future<List<Transfer>?> pickPaidTransfers(
  BuildContext context,
  GroupAccount a,
) => showAppSheet<List<Transfer>>(
  context,
  title: 'Quedar a mano',
  builder: (_) => _PaidForm(a),
);

class _PaidForm extends StatefulWidget {
  const _PaidForm(this.account);

  final GroupAccount account;

  @override
  State<_PaidForm> createState() => _PaidFormState();
}

class _PaidFormState extends State<_PaidForm> {
  late final Set<Transfer> _paid = {...widget.account.transfers};
  bool _tried = false;

  void _save() {
    if (_paid.isEmpty) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    closeWith(context, [
      for (final t in widget.account.transfers)
        if (_paid.contains(t)) t,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.account;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetText(
          'La plata la pasan entre ustedes. Deja marcados los pagos que ya se '
          'hicieron y los anotamos en ${a.group.name}.',
        ),
        for (final t in a.transfers)
          _PaidRow(
            from: a.person(t.from),
            to: a.person(t.to),
            amount: t.amount,
            value: _paid.contains(t),
            onChanged: ({required on}) => setState(() {
              on ? _paid.add(t) : _paid.remove(t);
            }),
          ),
        Padding(
          padding: AppSpace.side,
          child: FieldMessage(
            error: _tried && _paid.isEmpty ? 'Marca al menos un pago.' : null,
          ),
        ),
        SheetButtons(
          children: [
            AppButton(
              label: _paid.length == 1
                  ? 'Anotar 1 pago'
                  : _paid.isEmpty
                  ? 'Anotar pagos'
                  : 'Anotar ${_paid.length} pagos',
              onPressed: _save,
            ),
          ],
        ),
      ],
    );
  }
}

/// Un pago que falta, con su casilla: quién le pagó a quién y, a la derecha,
/// cuánto.
class _PaidRow extends StatelessWidget {
  const _PaidRow({
    required this.from,
    required this.to,
    required this.amount,
    required this.value,
    required this.onChanged,
  });

  final Person from;
  final Person to;
  final int amount;
  final bool value;
  final void Function({required bool on}) onChanged;

  @override
  Widget build(BuildContext context) {
    final who = paidBackLine(from, to);
    final style = AppTypography.strong.copyWith(color: context.colors.ink);
    return MergeSemantics(
      child: Semantics(
        label: paidBackLine(from, to, amount, Cop.spoken),
        child: RowInk(
          onTap: () {
            Haptics.select();
            onChanged(on: !value);
          },
          child: Padding(
            padding: checkPadding,
            child: Row(
              crossAxisAlignment: isLargeText(context)
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                CheckMark(value: value),
                Expanded(
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.sm,
                      ),
                      // Una cifra nunca se parte: si no cabe, baja entera.
                      child: TitleValue(
                        body: Text(who, style: style),
                        value: MoneyText(amount, animate: false),
                        longestWord: longestWord(context, who, style),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Un gasto o un pago ya anotado
// ---------------------------------------------------------------------------

/// Cómo se repartió un gasto. Devuelve `true` si se pide eliminarlo.
Future<bool> showExpenseSheet(
  BuildContext context,
  GroupAccount a,
  SharedExpense e,
  DateTime now,
) async {
  final delete = await showAppSheet<bool>(
    context,
    title: e.title,
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactList(
          children: [
            FactRow('Cuándo', capital(dayOf(e.date, now))),
            FactRow.money(paidByLine(a.person(e.paidBy)), e.amount),
            for (final s in e.shares.entries)
              FactRow.money(shareLine(a.person(s.key)), s.value),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        _DeleteButton(
          'Eliminar gasto',
          onPressed: () => closeWith(context, true),
        ),
      ],
    ),
  );
  return delete ?? false;
}

/// Un pago anotado. Devuelve `true` si se pide eliminarlo.
Future<bool> showPaymentSheet(
  BuildContext context,
  GroupAccount a,
  Settlement s,
  DateTime now,
) async {
  final from = a.person(s.from);
  final to = a.person(s.to);
  final delete = await showAppSheet<bool>(
    context,
    title: paidBackLine(from, to, s.amount),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetText(
          'Lo anotaste ${onDay(s.date, now)} para quedar a mano. Si lo '
          'eliminas, vuelve a deberse.',
        ),
        _DeleteButton(
          'Eliminar pago',
          onPressed: () => closeWith(context, true),
        ),
      ],
    ),
  );
  return delete ?? false;
}

class _DeleteButton extends StatelessWidget {
  const _DeleteButton(this.label, {required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: AppButton.text(
      label: label,
      icon: AppIcons.delete,
      color: context.colors.danger,
      onPressed: onPressed,
    ),
  );
}

// ---------------------------------------------------------------------------
// El grupo
// ---------------------------------------------------------------------------

enum GroupOption { people, delete }

Future<GroupOption?> showGroupOptions(BuildContext context, GroupAccount a) {
  final people = namesOf(a.group.members);
  return showAppSheet<GroupOption>(
    context,
    title: a.group.name,
    builder: (context) {
      final c = context.colors;
      return RowGroup(
        children: [
          RowTile(
            leading: const LeadingIcon(AppIcons.people),
            title: 'Personas del grupo',
            subtitle: capital(people),
            onTap: () => closeWith(context, GroupOption.people),
          ),
          RowTile(
            leading: LeadingIcon(
              AppIcons.delete,
              tint: Tint(c.dangerInk, c.dangerSoft),
            ),
            title: 'Eliminar grupo',
            showChevron: false,
            onTap: () => closeWith(context, GroupOption.delete),
          ),
        ],
      );
    },
  );
}

/// Qué se quiere hacer con las personas del grupo.
sealed class PeopleChoice {
  const PeopleChoice();
}

class AddPerson extends PeopleChoice {
  const AddPerson();
}

class RemovePerson extends PeopleChoice {
  const RemovePerson(this.person);

  final Person person;
}

/// Quiénes están, cómo va cada quien, y sacar o agregar.
Future<PeopleChoice?> showGroupPeople(BuildContext context, GroupAccount a) =>
    showAppSheet<PeopleChoice>(
      context,
      title: 'Personas del grupo',
      builder: (context) => RowGroup(
        children: [
          for (final p in a.group.members)
            _MemberRow(
              p,
              balance: a.balanceOf(p),
              onRemove: p.isMe
                  ? null
                  : () => closeWith(context, RemovePerson(p)),
            ),
          RowTile(
            leading: const LeadingIcon(AppIcons.addPerson),
            title: 'Agregar a alguien',
            onTap: () => closeWith(context, const AddPerson()),
          ),
        ],
      ),
    );

/// Alguien del grupo. El botón de sacar va aparte de la fila: con lector de
/// pantalla son dos cosas distintas.
class _MemberRow extends StatelessWidget {
  const _MemberRow(this.person, {required this.balance, this.onRemove});

  final Person person;
  final int balance;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: RowTile(
          leading: PersonAvatar.of(person),
          title: person.label,
          subtitle: balanceLineOf(person, balance),
          semanticLabel: balanceSentence(person, balance, pesos: Cop.spoken),
        ),
      ),
      if (onRemove != null)
        Padding(
          padding: const EdgeInsets.only(right: AppSpace.xs),
          child: CircleButton(
            icon: AppIcons.removePerson,
            tooltip: 'Sacar a ${person.name}',
            onTap: onRemove,
          ),
        ),
    ],
  );
}

/// Sacar a alguien no borra lo que debe: lo dice antes.
Future<bool> confirmRemoval(BuildContext context, GroupAccount a, Person p) {
  final pending = [
    for (final t in a.transfers)
      if (t.from == p.id || t.to == p.id)
        owesLine(a.person(t.from), a.person(t.to), t.amount),
  ];
  return confirmDestructive(
    context,
    title: '¿Sacar a ${p.name} de ${a.group.name}?',
    message: pending.isEmpty
        ? 'Está a mano. Los gastos de antes se quedan en el grupo; solo deja '
              'de aparecer en los nuevos.'
        : '${pending.join('. ')}. Eso no se borra: sigue en las cuentas hasta '
              'que queden a mano. Solo deja de aparecer en los gastos nuevos.',
    confirmLabel: 'Sacar a ${p.name}',
  );
}

/// Eliminar un grupo borra lo que falta por pagar: lo nombra.
Future<bool> confirmGroupDeletion(BuildContext context, GroupAccount a) {
  final n = a.expenses.length;
  final expenses = n == 1 ? 'su gasto' : 'sus $n gastos';
  final String lost;
  if (a.transfers.isEmpty) {
    lost = n == 0
        ? 'Aún no tiene gastos.'
        : 'Están a mano. Se ${n == 1 ? 'borra' : 'borran'} $expenses.';
  } else {
    final pending = a.transfers.length > 3
        ? 'Faltan ${a.transfers.length} pagos para quedar a mano'
        : sentences([
            for (final t in a.transfers)
              owesLine(a.person(t.from), a.person(t.to), t.amount),
          ]);
    lost = '$pending. Eso se pierde, junto con $expenses.';
  }
  return confirmDestructive(
    context,
    title: '¿Eliminar ${a.group.name}?',
    message: '$lost No se puede deshacer.',
    confirmLabel: 'Eliminar ${a.group.name}',
  );
}
