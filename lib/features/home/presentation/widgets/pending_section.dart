import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/notifications/presentation/notice_row.dart';

/// Lo que hay que resolver en la vista activa, sin los pagos: esos van en "Lo
/// que viene".
///
/// Conserva la carga y la falla: decir "todo en orden" sin haber mirado sería
/// mentira.
final pendingInScopeProvider = Provider<AsyncValue<List<Notice>>>((ref) {
  final scope = ref.watch(scopeProvider);
  return ref
      .watch(noticesProvider)
      .whenData(
        (all) => [
          for (final n in all)
            if (n.actionable &&
                n.kind != NoticeKind.payments &&
                n.visibleIn(scope))
              n,
        ],
      );
});

/// "Por ordenar": lo que falta para que las cuentas digan la verdad
/// (reconectar, confirmar, revisar). Sin pendientes, lo dice en una línea.
class PendingSection extends ConsumerWidget {
  const PendingSection({super.key});

  static const int _shown = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(pendingInScopeProvider);
    final pending = notices.value;
    if (pending == null) {
      return notices.hasError
          ? const _Unknown()
          : const Padding(
              padding: EdgeInsets.only(top: AppSpace.lg),
              child: SkeletonRows(count: _shown),
            );
    }
    if (pending.isEmpty) return const _AllSorted();
    return Section(
      title: 'Por ordenar',
      count: pending.length,
      first: true,
      action: pending.length > _shown ? 'Ver todo' : null,
      actionLabel: 'Ver los ${pending.length} pendientes',
      onAction: () => context.push(Routes.notifications),
      children: [
        RowGroup(
          children: [
            for (final n in pending.take(_shown))
              NoticeRow(n, onTap: () => openNotice(context, n)),
          ],
        ),
      ],
    );
  }
}

/// No se pudo revisar: ni "todo en orden" ni una lista a medias.
class _Unknown extends ConsumerWidget {
  const _Unknown();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.md),
    child: InlineNotice(
      icon: AppIcons.info,
      title: 'No pudimos revisar si tienes algo por resolver',
      actionLabel: 'Reintentar',
      onAction: () => retryAll(ref, noticeSources),
    ),
  );
}

class _AllSorted extends StatelessWidget {
  const _AllSorted();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.lg),
      child: Row(
        children: [
          ExcludeSemantics(child: Icon(AppIcons.success, color: c.income)),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              'Todo en orden. No tienes nada por resolver.',
              style: AppTypography.strong.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// Abre lo que resuelve un aviso.
void openNotice(BuildContext context, Notice n) {
  if (Routes.isTab(n.route)) {
    context.go(n.route);
  } else {
    unawaited(context.push(n.route));
  }
}
