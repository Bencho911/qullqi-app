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

/// Lo que hay que resolver en la vista activa: lo mismo que cuenta la campana.
@immutable
class PendingInScope {
  const PendingInScope({required this.notices, required this.payments});

  factory PendingInScope.of(Iterable<Notice> pending) => PendingInScope(
    notices: [
      for (final n in pending)
        if (n.kind != NoticeKind.payments) n,
    ],
    payments: [
      for (final n in pending)
        if (n.kind == NoticeKind.payments) n,
    ],
  );

  final List<Notice> notices;

  /// Los pagos van aparte: uno por uno ya salen en "Lo que viene".
  final List<Notice> payments;

  int get count => notices.length + payments.length;
}

/// Conserva la carga y la falla: decir "todo en orden" sin haber mirado sería
/// mentira.
final pendingInScopeProvider = Provider<AsyncValue<PendingInScope>>((ref) {
  final scope = ref.watch(scopeProvider);
  final notices = ref.watch(noticesProvider);
  return combineAsync(
    [notices],
    () => PendingInScope.of(
      notices.requireValue.where((n) => n.actionable && n.visibleIn(scope)),
    ),
  );
});

/// "Por resolver": lo que falta para que las cuentas digan la verdad
/// (reconectar, confirmar, revisar) y, en una línea, los pagos. Sin
/// pendientes, lo dice.
class PendingSection extends ConsumerWidget {
  const PendingSection({super.key, this.inTrouble = false});

  /// Falta plata, o hay un pago vencido en la lista de abajo y los avisos de
  /// pagos están apagados. No se cuenta aquí, pero tampoco está "todo en
  /// orden".
  final bool inTrouble;

  static const int _shown = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pendingInScopeProvider);
    final pending = state.value;
    if (pending == null) {
      return state.hasError
          ? _Unknown(retrying: state.isLoading)
          : const NoticesSkeleton(
              what: 'lo que tienes por resolver',
              count: _shown,
            );
    }
    final PendingInScope(:notices, :payments, :count) = pending;
    if (count == 0) {
      return inTrouble ? const SizedBox.shrink() : const _AllSorted();
    }
    return Section(
      title: 'Por resolver',
      count: count,
      first: true,
      action: notices.length > _shown ? 'Ver todo' : null,
      actionLabel: 'Ver los $count pendientes',
      onAction: () => context.push(Routes.notifications),
      children: [
        RowGroup(
          children: [
            for (final n in notices.take(_shown)) PendingNotice(n),
            if (payments.isNotEmpty) _PaymentsLine(payments),
          ],
        ),
      ],
    );
  }
}

/// Cuántos de los pendientes son pagos. Lleva a la lista donde se hacen.
class _PaymentsLine extends StatelessWidget {
  const _PaymentsLine(this.payments);

  final List<Notice> payments;

  @override
  Widget build(BuildContext context) {
    final n = payments.length;
    final late = payments.where((p) => p.tone == NoticeTone.danger).length;
    final phrase = switch (late) {
      0 => n == 1 ? '1 pago por vencer' : '$n pagos por vencer',
      _ when late == n => n == 1 ? '1 pago vencido' : '$n pagos vencidos',
      1 => '$n pagos, 1 vencido',
      _ => '$n pagos, $late vencidos',
    };
    return PendingRow(
      icon: AppIcons.calendar,
      tone: late > 0 ? NoticeTone.danger : NoticeTone.warning,
      title: phrase,
      action: 'Ver pagos',
      spoken: '$phrase. Ver pagos',
      onTap: () => context.go(Routes.payments),
    );
  }
}

/// No se pudo revisar: ni "todo en orden" ni una lista a medias.
class _Unknown extends ConsumerWidget {
  const _Unknown({required this.retrying});

  final bool retrying;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.md),
    child: InlineNotice(
      icon: AppIcons.offline,
      title: 'No pudimos revisar qué tienes pendiente',
      actionLabel: 'Reintentar',
      busyLabel: retrying ? 'Cargando…' : null,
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
          ExcludeSemantics(child: Icon(AppIcons.success, color: c.ink)),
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
