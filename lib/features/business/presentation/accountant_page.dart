import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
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
        Section(
          title: 'Un archivo de Excel',
          first: true,
          children: [
            ChoiceChips<ExportPeriod>(
              label: 'Qué periodo exportar',
              options: [
                for (final p in ExportPeriod.values) Choice(p, p.label),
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
    final sources = [invoicesProvider, billsProvider, transactionsProvider];
    void retry() => retryAll(ref, sources);
    return switch (export) {
      AsyncValue(value: final file?) => Column(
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
          StaleNotice(
            sources: [for (final s in sources) ref.watch(s)],
            what: 'lo del negocio',
            onRetry: retry,
          ),
        ],
      ),
      AsyncError() => Padding(
        padding: const EdgeInsets.only(top: AppSpace.xs),
        child: InlineNotice(
          tone: MessageTone.danger,
          title: 'No pudimos cargar todo lo del negocio',
          message: 'Sin todo, el archivo le llegaría incompleto a tu contador.',
          actionLabel: 'Reintentar',
          onAction: retry,
        ),
      ),
      _ => Semantics(
        label: 'Cargando lo del negocio',
        liveRegion: true,
        child: const SkeletonRows(count: 3),
      ),
    };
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
class _People extends ConsumerWidget {
  const _People();

  Future<void> _revoke(
    BuildContext context,
    WidgetRef ref,
    AccountantInvite invite,
  ) async {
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
    if (!ok || !context.mounted) return;
    final repo = ref.read(accountantRepositoryProvider);
    final done = await runOrExplain(
      context,
      () => repo.revoke(invite.id),
      failed: 'No pudimos quitar $what. Intenta de nuevo.',
    );
    if (done && context.mounted) {
      showToast(context, 'Quitamos $what de ${invite.email}');
    }
  }

  Future<void> _invite(BuildContext context) async {
    final email = await showAppSheet<String>(
      context,
      title: 'Invitar a tu contador',
      guarded: true,
      builder: (_) => const _InviteForm(),
    );
    if (email != null && context.mounted) {
      showToast(context, 'Invitaste a $email');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invites = ref.watch(accountantInvitesProvider);
    return Section(
      title: 'Quién puede ver tu negocio',
      children: [
        AsyncView(
          value: invites,
          what: 'quién tiene acceso',
          onRetry: () => ref.invalidate(accountantInvitesProvider),
          loading: const SkeletonRows(count: 1),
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
                      _Person(i, onTap: () => _revoke(context, ref, i)),
                    RowTile(
                      leading: const LeadingIcon(AppIcons.addPerson),
                      title: 'Invitar a tu contador',
                      subtitle: 'Con su correo',
                      onTap: () => _invite(context),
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
  const _Person(this.invite, {required this.onTap});

  final AccountantInvite invite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = invite;
    final pending = i.status == InviteStatus.pending;
    final since =
        '${pending ? 'Invitación pendiente desde' : 'Con acceso desde'} el '
        '${Dates.dayMonth(i.createdAt)}';
    final action = pending ? 'Quitar invitación' : 'Quitar acceso';
    return RowTile(
      leading: const LeadingIcon(AppIcons.person),
      title: _wrapEmail(i.email),
      subtitle: since,
      semanticLabel: '${i.email}. $since. $action',
      showChevron: false,
      trailing: Icon(AppIcons.removePerson, color: context.colors.inkMuted),
      onTap: onTap,
    );
  }
}

/// El correo de la persona a invitar. Devuelve el correo si quedó invitada.
class _InviteForm extends ConsumerStatefulWidget {
  const _InviteForm();

  @override
  ConsumerState<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends ConsumerState<_InviteForm> with BusyAction {
  final _address = TextEditingController();
  bool _tried = false;

  /// La hoja tapa los avisos breves: la falla se dice aquí mismo.
  bool _failed = false;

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
    await runBusy(() async {
      try {
        sent = await ref
            .read(accountantRepositoryProvider)
            .invite(_address.text);
      } on Object {
        if (mounted) setState(() => _failed = true);
      }
    }, failed: '');
    if (sent != null && mounted) context.finish(sent!.email);
  }

  @override
  Widget build(BuildContext context) => DiscardGuard(
    dirty: _address.text.trim().isNotEmpty,
    busy: busy,
    title: '¿Descartar esta invitación?',
    confirmLabel: 'Descartar invitación',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Correo de tu contador',
          hint: 'contadora@ejemplo.co',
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
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.lg),
          child: AppButton(
            label: 'Invitar a ver el negocio',
            loading: busy,
            loadingLabel: 'Invitando…',
            onPressed: _send,
          ),
        ),
      ],
    ),
  );
}
