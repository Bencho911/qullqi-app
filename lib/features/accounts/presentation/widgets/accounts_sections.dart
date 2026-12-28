import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/people_balance.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// Lo que suma un grupo, a la derecha de su título. Lo que se debe lleva la
/// palabra: no es plata que tengas.
class GroupTotal extends StatelessWidget {
  const GroupTotal(this.value, {super.key, this.owed = false});

  final int value;
  final bool owed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: owed
        ? 'Debes ${Cop.spoken(value)}'
        : 'En total ${Cop.spoken(value)}',
    excludeSemantics: true,
    // Con letra muy grande, la cifra baja entera a su propia línea.
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (owed)
          Text(
            'Debes ',
            style: AppTypography.body.copyWith(color: context.colors.inkMuted),
          ),
        MoneyText(value),
      ],
    ),
  );
}

/// Acceso al plan para salir antes de las tarjetas.
class DebtPlanLink extends StatelessWidget {
  const DebtPlanLink({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const RowDivider(),
      RowTile(
        leading: const LeadingIcon(AppIcons.debtPlan),
        title: 'Plan para tus tarjetas',
        subtitle: 'Cuándo terminas de pagar y cuánto te ahorras',
        onTap: () => context.push(Routes.debtPlan),
      ),
    ],
  );
}

/// Lo invertido, en una fila que abre la lista. Si no cargó, lo dice: el
/// patrimonio de arriba está incompleto por eso.
class InvestmentsSection extends ConsumerWidget {
  const InvestmentsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(scopeProvider);
    void open() => context.push(Routes.investments);
    return switch (ref.watch(investmentsProvider).settled) {
      AsyncValue(:final value?) => _loaded(
        Portfolio.of(value.where((i) => i.ownership.visibleIn(scope))),
        scope,
        open,
      ),
      AsyncError(:final isLoading) => Section(
        title: 'Inversiones',
        children: [MissingInvestments(retrying: isLoading)],
      ),
      _ => Section(
        title: 'Inversiones',
        children: [
          SkeletonRows(
            count: 1,
            onRetry: () => ref.invalidate(investmentsProvider),
          ),
        ],
      ),
    };
  }

  Widget _loaded(Portfolio p, Scope scope, VoidCallback open) {
    if (p.isEmpty) {
      return Section(
        title: 'Inversiones',
        children: [
          RowTile(
            leading: const LeadingIcon(AppIcons.investments),
            title: 'Suma lo que tienes invertido',
            subtitle: 'CDT, fondos, acciones, cripto o pensión voluntaria',
            onTap: open,
          ),
        ],
      );
    }
    final n = p.items.length;
    final expired = p.items.where((i) => i.needsReconnect).toList();
    final missing = expired.length == 1
        ? expired.single.place
        : '${expired.length}';
    return Section(
      title: 'Inversiones',
      trailing: GroupTotal(p.value, key: ValueKey(('inversiones', scope))),
      children: [
        RowTile(
          leading: const LeadingIcon(AppIcons.investments),
          title: n == 1 ? p.items.single.name : '$n inversiones',
          subtitle: sentences([
            gainPhrase(p.gain),
            if (expired.isNotEmpty) 'Falta reconectar $missing',
          ]),
          onTap: open,
        ),
      ],
    );
  }
}

/// Las inversiones no cargaron: el patrimonio está incompleto por eso.
class MissingInvestments extends ConsumerWidget {
  const MissingInvestments({required this.retrying, super.key});

  /// Se están volviendo a pedir.
  final bool retrying;

  @override
  Widget build(BuildContext context, WidgetRef ref) => InlineNotice(
    icon: AppIcons.offline,
    title: 'No pudimos cargar tus inversiones',
    message: 'Por eso tu patrimonio está incompleto.',
    actionLabel: 'Reintentar',
    busyLabel: retrying ? 'Cargando…' : null,
    onAction: () => ref.invalidate(investmentsProvider),
  );
}

/// Grupos, deudas y metas con otras personas, con cómo van las cuentas.
///
/// Si no se pudo saber, lo dice: con el texto de quien no tiene nada parecería
/// que sus deudas se borraron.
class PeopleSection extends ConsumerWidget {
  const PeopleSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Es plata personal: en Negocio queda el acceso, sin cifras.
    final personal = ref.watch(scopeProvider) != Scope.business;
    final balance = personal ? ref.watch(peopleBalanceProvider) : null;
    final subtitle = switch (balance) {
      null => 'La casa, un viaje, un préstamo',
      AsyncValue(:final value?) => _phrase(value),
      AsyncError() => 'No pudimos cargar cómo van las cuentas',
      _ => 'Cargando cómo van las cuentas…',
    };
    return Section(
      title: 'Con otras personas',
      children: [
        SlowRow(
          loading: balance != null && !balance.hasValue && !balance.failed,
          builder: ({required slow}) => RowTile(
            leading: const LeadingIcon(AppIcons.people),
            title: 'Grupos, deudas y metas',
            subtitle: slow ? SlowRow.message : subtitle,
            onTap: () {
              if (slow) retryAll(ref, peopleSources);
              unawaited(context.push(Routes.sharingHub));
            },
          ),
        ),
      ],
    );
  }

  static String _phrase(DebtTotals t) {
    if (t.even) return 'Nadie te debe y no debes nada';
    if (t.iOwe == 0) return 'Te deben ${Cop.format(t.owedToMe)}';
    if (t.owedToMe == 0) return 'Debes ${Cop.format(t.iOwe)}';
    return 'Te deben ${Cop.format(t.owedToMe)} y debes '
        '${Cop.format(t.iOwe)}';
  }
}

/// Las dos formas de agregar una cuenta.
class AddAccountSection extends StatelessWidget {
  const AddAccountSection({super.key});

  @override
  Widget build(BuildContext context) => Section(
    title: 'Agregar una cuenta',
    children: [
      RowGroup(
        children: [
          RowTile(
            leading: const LeadingIcon(AppIcons.connect),
            title: 'Conectar un banco',
            subtitle: 'O una billetera. No tienes que escribir el saldo',
            onTap: () => context.push(Routes.connectAccount),
          ),
          RowTile(
            leading: const LeadingIcon(AppIcons.edit),
            title: 'Agregarla a mano',
            subtitle: 'Efectivo, una cooperativa o un banco que no se conecta',
            onTap: () => context.push(Routes.manualAccount),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.lg),
      const TrustNote(
        'Inti nunca te pide la clave del banco. Puedes quitar el permiso '
        'cuando quieras, desde cada cuenta.',
      ),
    ],
  );
}
