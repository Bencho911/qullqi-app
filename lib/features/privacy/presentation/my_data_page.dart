import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/privacy/data/my_data.dart';
import 'package:inti/features/profile/domain/app_info.dart';
import 'package:inti/features/profile/presentation/account_actions.dart';
import 'package:inti/features/profile/presentation/widgets/settings_block.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';

/// Lo que guarda Inti, dicho como se dice en la app, en el orden en que se
/// muestra. La clave es la sección de la copia.
const Map<String, String> _labels = {
  'cuentas': 'Cuentas',
  'movimientos': 'Movimientos',
  'pagos_fijos': 'Pagos fijos',
  'presupuestos': 'Presupuestos',
  'metas': 'Metas',
  'reglas': 'Reglas de categorías',
  'inversiones': 'Inversiones',
  'grupos': 'Grupos',
  'gastos_de_grupo': 'Gastos de grupo',
  'pagos_entre_personas': 'Pagos entre personas',
  'deudas_con_personas': 'Deudas con personas',
  'metas_compartidas': 'Metas compartidas',
  'facturas': 'Facturas de clientes',
  'facturas_mensuales': 'Facturas mensuales',
  'cotizaciones': 'Cotizaciones',
  'enlaces_de_pago': 'Enlaces de pago',
  'pagos_a_proveedores': 'Pagos a proveedores',
  'contadores': 'Contadores invitados',
};

/// "6 cuentas, 25 movimientos y 41 cosas más".
String _summary(Map<String, int> counts) {
  String some(int n, String one, String many) => '$n ${n == 1 ? one : many}';
  final accounts = counts['cuentas'] ?? 0;
  final movements = counts['movimientos'] ?? 0;
  final rest = counts.values.fold(0, (s, n) => s + n) - accounts - movements;
  final parts = [
    if (accounts > 0) some(accounts, 'cuenta', 'cuentas'),
    if (movements > 0) some(movements, 'movimiento', 'movimientos'),
    if (rest > 0) some(rest, 'cosa más', 'cosas más'),
  ];
  return switch (parts) {
    [] => 'Todavía no has registrado nada.',
    [final only] => '$only.',
    [...final first, final last] => '${first.join(', ')} y $last.',
  };
}

/// Tu información en Inti: qué guarda, cómo te llevas una copia y cómo
/// eliminas tu cuenta.
class MyDataPage extends ConsumerWidget {
  const MyDataPage({super.key});

  Future<void> _showAll(BuildContext context, Map<String, int> counts) =>
      showAppSheet<void>(
        context,
        title: 'Lo que has registrado',
        builder: (_) => FactList(
          children: [
            for (final e in _labels.entries)
              if (counts[e.key] case final n?) FactRow(e.value, '$n'),
          ],
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(myDataProvider);
    final user = ref.watch(currentUserProvider);
    final day = ref.watch(nowProvider).toIso8601String().split('T').first;
    final counts = data.value?.export.counts ?? const <String, int>{};
    final movements = counts['movimientos'] ?? 0;
    final document = ref.watch(taxDocumentProvider);
    final loading = !data.hasValue && !data.hasError;
    return AppPage(
      title: 'Tu información en Inti',
      subtitle: 'Es tuya: mírala, llévate una copia o elimínala.',
      grouped: true,
      children: [
        // La copia sale con lo último que se tiene: si no es de hoy, se dice.
        FreshnessNotice(myDataSources),
        SettingsBlock(
          title: 'Qué guardamos',
          withLeading: false,
          note:
              'No guardamos las claves de tus bancos, y tu PIN no sale de este '
              'teléfono.',
          children: [
            FactRow('Nombre', user.fullName),
            FactRow('Correo', breakableEmail(user.email)),
            FactRow('Celular', user.phone),
            if (document != null)
              FactRow('Documento para impuestos', document.masked),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RowTile(
                  title: 'Lo que has registrado',
                  subtitle: switch (data) {
                    AsyncValue(hasValue: true) => _summary(counts),
                    AsyncError() => 'No pudimos cargarlo.',
                    _ => 'Cargando…',
                  },
                  enabled: counts.isNotEmpty,
                  onTap: () => unawaited(_showAll(context, counts)),
                ),
                // Son muchas fuentes: basta con que una no responda.
                if (loading) const SlowLoad(),
              ],
            ),
          ],
        ),
        if (data.failed)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: InlineNotice(
              tone: MessageTone.warning,
              title: 'No pudimos cargar todos tus datos',
              message:
                  'Puede ser tu internet o una falla nuestra. No sacamos la '
                  'copia hasta tenerlos todos, para que no salga incompleta.',
              actionLabel: 'Reintentar',
              busyLabel: data.isLoading ? 'Cargando…' : null,
              onAction: () => retryAll(ref, myDataSources),
            ),
          ),
        SettingsBlock(
          title: 'Saca una copia',
          // Una copia a medias parece completa y no lo es.
          note: loading
              ? 'Podrás sacarla cuando carguen todos tus datos.'
              : 'Lleva información de tu plata: envíala solo a quien le '
                    'tengas confianza.',
          children: [
            _CopyRow(
              icon: AppIcons.table,
              title: 'Movimientos en Excel',
              subtitle: data.hasValue && movements == 0
                  ? 'Todavía no tienes movimientos.'
                  : 'Con su fecha, cuenta, categoría y nota.',
              fileName: 'inti-movimientos-$day.csv',
              mimeType: 'text/csv',
              copied: 'Copiamos tus movimientos',
              content: movements == 0 ? null : data.value?.movementsCsv,
            ),
            _CopyRow(
              icon: AppIcons.export,
              title: 'Todo, para otra app',
              subtitle: 'Un solo archivo con todo lo que guardamos.',
              fileName: 'inti-copia-$day.json',
              mimeType: 'application/json',
              copied: 'Copiamos todos tus datos',
              content: data.hasValue
                  ? () => data.requireValue.export.json
                  : null,
            ),
          ],
        ),
        const SettingsBlock(
          title: 'Eliminar tu cuenta',
          note:
              'Se borra todo lo que registraste y no se puede deshacer. Tu '
              'plata y tus cuentas en los bancos siguen igual.',
          children: [_DeleteRow()],
        ),
      ],
    );
  }
}

/// Eliminar la cuenta. Mientras el servidor la borra lo dice, y no deja pedirlo
/// dos veces.
class _DeleteRow extends ConsumerStatefulWidget {
  const _DeleteRow();

  @override
  ConsumerState<_DeleteRow> createState() => _DeleteRowState();
}

class _DeleteRowState extends ConsumerState<_DeleteRow> with BusyAction {
  Future<void> _delete() async {
    if (!await confirmDeletion(context) || !mounted) return;
    // Si la persona sale de aquí mientras tanto, igual se termina: la cuenta ya
    // no existe y la sesión no puede quedar abierta.
    final app = lastingContext(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final deleted = await runBusy(
      ref.read(authRepositoryProvider).deleteAccount,
      failed: 'No pudimos eliminar tu cuenta. Sigue como estaba.',
    );
    if (deleted && app.mounted) await leaveNothing(app, container);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: busy,
      child: RowTile(
        leading: LeadingIcon(
          AppIcons.delete,
          tint: Tint(c.dangerInk, c.dangerSoft),
        ),
        title: busy ? 'Eliminando tu cuenta…' : 'Eliminar mi cuenta de Inti',
        showChevron: false,
        enabled: !busy,
        onTap: () => unawaited(_delete()),
      ),
    );
  }
}

/// Un archivo para llevarse. Pide confirmar quién eres y abre la hoja de
/// compartir del teléfono.
class _CopyRow extends ConsumerStatefulWidget {
  const _CopyRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.fileName,
    required this.mimeType,
    required this.copied,
    required this.content,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String fileName;
  final String mimeType;
  final String copied;

  /// Arma el archivo; `null` mientras no se puede sacar completo.
  final String Function()? content;

  @override
  ConsumerState<_CopyRow> createState() => _CopyRowState();
}

class _CopyRowState extends ConsumerState<_CopyRow> with BusyAction {
  Future<void> _share() => runBusy(
    () async {
      final ok = await confirmIdentity(
        context,
        reason: 'Para sacar una copia de tu información.',
      );
      if (!ok || !mounted) return;
      final w = widget;
      await shareFile(
        context,
        ref,
        w.content!(),
        name: w.fileName,
        mimeType: w.mimeType,
        copied: w.copied,
      );
    },
    failed: 'No pudimos preparar el archivo. Intenta de nuevo.',
    limit: null,
  );

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final c = context.colors;
    return RowTile(
      leading: LeadingIcon(w.icon),
      title: w.title,
      subtitle: w.subtitle,
      enabled: w.content != null && !busy,
      showChevron: false,
      trailing: Icon(AppIcons.share, size: AppSize.iconSm, color: c.inkMuted),
      onTap: () => unawaited(_share()),
    );
  }
}
