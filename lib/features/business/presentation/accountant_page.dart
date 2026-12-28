import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/app/freshness.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/accountant.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

/// Un correo largo se parte después de la arroba o antes de un punto, nunca a
/// mitad de palabra.
String _wrapEmail(String email) =>
    email.replaceFirst('@', '@\u200B').replaceAll('.', '\u200B.');

/// De donde sale el archivo.
final List<ProviderBase<Object?>> _sources = [
  invoicesProvider,
  billsProvider,
  transactionsProvider,
];

/// Tu contador: el archivo con lo del negocio y quién puede verlo por su
/// cuenta.
class AccountantPage extends ConsumerStatefulWidget {
  const AccountantPage({super.key});

  @override
  ConsumerState<AccountantPage> createState() => _AccountantPageState();
}

class _AccountantPageState extends ConsumerState<AccountantPage>
    with BusyAction {
  ExportPeriod _period = ExportPeriod.thisMonth;

  Future<void> _export(BuildContext button, AccountantExport file) => runBusy(
    () => shareFile(
      button,
      ref,
      file.csv,
      name: _period.fileName(ref.read(nowProvider)),
      mimeType: 'text/csv',
      copied: 'Copiamos el archivo para que lo pegues en Excel',
    ),
    failed: 'No pudimos preparar el archivo. Intenta de nuevo.',
    limit: null,
  );

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowProvider);
    final export = ref.watch(accountantExportProvider(_period));
    final file = export.value;
    // Se ofrece si hay algo de ese año: a quien apenas empieza no le dice nada.
    final last = ref
        .watch(accountantExportProvider(ExportPeriod.lastYear))
        .value;
    return AppPage(
      title: 'Tu contador',
      subtitle:
          'Mándale las cuentas del negocio en un archivo, o dale acceso para '
          'que las mire cuando quiera.',
      footer: ActionBar(
        note: file != null && file.rows > 0
            ? null
            : _WhyNot(export, period: _period.nameAt(now)),
        primary: Builder(
          builder: (button) => AppButton(
            label: 'Exportar a Excel',
            icon: AppIcons.export,
            loading: busy,
            loadingLabel: 'Preparando el archivo…',
            onPressed: file == null || file.rows == 0
                ? null
                : () => _export(button, file),
          ),
        ),
      ),
      children: [
        FreshnessNotice([..._sources, accountantInvitesProvider]),
        const BehindNotice(scope: Scope.business),
        Section(
          title: 'Un archivo de Excel',
          first: true,
          children: [
            ChoiceChips<ExportPeriod>(
              label: 'Qué periodo exportar',
              options: [
                for (final p in ExportPeriod.values)
                  if (p != ExportPeriod.lastYear || (last?.rows ?? 0) > 0)
                    Choice(p, p.label),
              ],
              selected: _period,
              onSelected: (p) => setState(() => _period = p),
            ),
            const SizedBox(height: AppSpace.xs),
            _Contents(export),
          ],
        ),
        const _People(),
        const Section(
          title: 'Qué pasa si le das acceso',
          children: [
            RowGroup(
              children: [
                RowTile(
                  leading: LeadingIcon(AppIcons.show),
                  title: 'Ve lo del negocio',
                  subtitle:
                      'Facturas, pagos a proveedores, ingresos, gastos e IVA.',
                ),
                RowTile(
                  leading: LeadingIcon(AppIcons.hide),
                  title: 'No ve lo demás',
                  subtitle:
                      'Ni tu plata personal, ni tus saldos, ni tus claves.',
                ),
                RowTile(
                  leading: LeadingIcon(AppIcons.lock),
                  title: 'No puede cambiar nada',
                  subtitle: 'Ni mover plata ni borrar.',
                ),
                RowTile(
                  leading: LeadingIcon(AppIcons.calendar),
                  title: 'Dura hasta que se lo quites',
                  subtitle: 'El acceso no se vence solo.',
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// Qué lleva el archivo. Si algo no cargó, no se arma: saldría incompleto.
class _Contents extends ConsumerWidget {
  const _Contents(this.export);

  final AsyncValue<AccountantExport> export;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void retry() => retryAll(ref, _sources);
    return Padding(
      padding: EdgeInsets.only(top: export.failed ? AppSpace.xs : 0),
      child: AsyncView(
        section: true,
        value: export,
        what: 'todo lo del negocio',
        onRetry: retry,
        loading: SkeletonRows(count: 3, onRetry: retry),
        builder: (file) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FactList(
              children: [
                FactRow('Facturas', '${file.invoices}'),
                FactRow('Compras a proveedores', '${file.bills}'),
                FactRow('Ingresos y gastos', '${file.movements}'),
              ],
            ),
            const SectionNote(
              'Cada pago dice a qué factura o compra corresponde, para que esa '
              'plata no se cuente dos veces.',
            ),
          ],
        ),
      ),
    );
  }
}

/// Por qué todavía no se puede exportar.
class _WhyNot extends StatelessWidget {
  const _WhyNot(this.export, {required this.period});

  final AsyncValue<AccountantExport> export;
  final String period;

  @override
  Widget build(BuildContext context) => Text(switch (export) {
    AsyncValue(hasValue: true) =>
      'No hay nada del negocio en $period. Elige otro periodo.',
    AsyncError() => 'Podrás exportar cuando carguemos todo.',
    _ => 'Cargamos todo para que el archivo salga completo.',
  }, style: AppTypography.small.copyWith(color: context.colors.inkMuted));
}

/// Quién puede ver el negocio, e invitar a alguien más.
class _People extends ConsumerStatefulWidget {
  const _People();

  @override
  ConsumerState<_People> createState() => _PeopleState();
}

class _PeopleState extends ConsumerState<_People> {
  /// A quiénes se les está quitando.
  final _leaving = <String>{};

  Future<void> _revoke(AccountantInvite invite) async {
    final pending = invite.status == InviteStatus.pending;
    final what = pending ? 'la invitación' : 'el acceso';
    final ok = await confirmDestructive(
      context,
      title: '¿Quitar $what de ${_wrapEmail(invite.email)}?',
      message: pending
          ? 'Ya no va a poder aceptarla. Puedes invitar de nuevo cuando '
                'quieras.'
          : 'Deja de ver tu negocio de inmediato. Puedes invitar de nuevo '
                'cuando quieras.',
      confirmLabel: 'Quitar $what',
    );
    if (!ok || !mounted) return;
    final repo = ref.read(accountantRepositoryProvider);
    setState(() => _leaving.add(invite.id));
    await changeAndTell(
      context,
      () => repo.revoke(invite.id),
      done: 'Quitamos $what de ${invite.email}',
      failed: 'No pudimos quitar $what. Intenta de nuevo.',
    );
    if (mounted) setState(() => _leaving.remove(invite.id));
  }

  Future<void> _invite() async {
    final action = SheetAction(
      'Invitar a ver el negocio',
      busyLabel: 'Invitando…',
    );
    final email = await showFormSheet<String>(
      context,
      title: 'Invitar a tu contador',
      action: action,
      builder: (_) => _InviteForm(action),
    );
    if (email != null && mounted) {
      showToast(context, 'Invitaste a $email');
    }
  }

  @override
  Widget build(BuildContext context) {
    final invites = ref.watch(accountantInvitesProvider);
    void retry() => ref.invalidate(accountantInvitesProvider);
    return Section(
      title: 'Quién puede ver tu negocio',
      children: [
        AsyncView(
          section: true,
          value: invites,
          what: 'quién tiene acceso',
          onRetry: retry,
          loading: SkeletonRows(count: 1, onRetry: retry),
          builder: (all) {
            final people = all
                .where((i) => i.status != InviteStatus.revoked)
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (people.isEmpty) const SectionNote('Por ahora, solo tú.'),
                RowGroup(
                  children: [
                    for (final i in people)
                      _Person(
                        i,
                        now: ref.watch(nowProvider),
                        leaving: _leaving.contains(i.id),
                        onTap: () => _revoke(i),
                      ),
                    RowTile(
                      leading: const LeadingIcon(AppIcons.addPerson),
                      title: 'Invitar a tu contador',
                      subtitle: 'Con su correo',
                      onTap: _invite,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Person extends StatelessWidget {
  const _Person(
    this.invite, {
    required this.now,
    required this.leaving,
    required this.onTap,
  });

  final AccountantInvite invite;
  final DateTime now;

  /// Se le está quitando.
  final bool leaving;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = invite;
    final pending = i.status == InviteStatus.pending;
    final since = leaving
        ? 'Quitando ${pending ? 'la invitación' : 'el acceso'}…'
        : '${pending ? 'Invitación pendiente desde' : 'Con acceso desde'} el '
              '${Dates.day(i.createdAt, now)}';
    final action = pending ? 'Quitar invitación' : 'Quitar acceso';
    return RowTile(
      leading: const LeadingIcon(AppIcons.person),
      title: _wrapEmail(i.email),
      subtitle: since,
      semanticLabel: leaving
          ? '${i.email}. $since'
          : '${i.email}. $since. $action',
      showChevron: false,
      trailing: Icon(AppIcons.removePerson, color: context.colors.inkMuted),
      onTap: leaving ? null : onTap,
    );
  }
}

/// El correo de la persona a invitar. Devuelve el correo si quedó invitada.
class _InviteForm extends ConsumerStatefulWidget {
  const _InviteForm(this.action);

  final SheetAction action;

  @override
  ConsumerState<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends ConsumerState<_InviteForm> with BusyAction {
  final _address = TextEditingController();
  bool _tried = false;

  /// La hoja tapa los avisos breves: la falla se dice aquí mismo.
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.action.onPressed = _send;
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  String? get _error {
    final email = _address.text.trim().toLowerCase();
    if (!_email.hasMatch(email)) {
      return email.isEmpty
          ? 'Escribe el correo de tu contador.'
          : 'Revisa el correo: le falta algo como @correo.com.';
    }
    final known = (ref.read(accountantInvitesProvider).value ?? const []).any(
      (i) => i.email == email && i.status != InviteStatus.revoked,
    );
    return known ? 'Esa persona ya está en la lista.' : null;
  }

  Future<void> _send() async {
    setState(() {
      _tried = true;
      _failed = false;
    });
    if (busy) return;
    if (_error != null) return revealErrors(context);
    AccountantInvite? sent;
    await widget.action.during(
      runBusy(() async {
        try {
          sent = await ref
              .read(accountantRepositoryProvider)
              .invite(_address.text);
        } on Object {
          if (mounted) setState(() => _failed = true);
        }
      }, failed: ''),
    );
    if (sent != null && mounted) context.finish(sent!.email);
  }

  @override
  Widget build(BuildContext context) => DiscardGuard(
    dirty: _address.text.trim().isNotEmpty,
    busy: busy,
    title: '¿Descartar esta invitación?',
    confirmLabel: 'Descartar invitación',
    child: AppField(
      label: 'Correo de tu contador',
      hint: _wrapEmail('contadora@ejemplo.co'),
      help: 'Va a poder mirar lo del negocio, sin cambiar nada.',
      controller: _address,
      autofocus: true,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.done,
      error: _failed
          ? 'No pudimos invitar a esta persona. Intenta de nuevo.'
          : _tried
          ? _error
          : null,
      onChanged: (_) => setState(() => _failed = false),
      onSubmitted: (_) => unawaited(_send()),
    ),
  );
}
