import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Cómo se llama cada fuente en una frase: "No pudimos actualizar tus cuentas".
final Map<ProviderBase<Object?>, String> _names = {
  accountsProvider: 'tus cuentas',
  transactionsProvider: 'tus movimientos',
  commitmentsProvider: 'tus pagos fijos',
  budgetsProvider: 'tus presupuestos',
  goalsProvider: 'tus metas',
  investmentsProvider: 'tus inversiones',
  invoicesProvider: 'tus facturas',
  billsProvider: 'lo que debes a proveedores',
  quotesProvider: 'tus cotizaciones',
  invoiceTemplatesProvider: 'tus facturas mensuales',
  paymentLinksProvider: 'tus enlaces de pago',
  accountantInvitesProvider: 'las invitaciones a tu contador',
  groupsProvider: 'tus grupos',
  sharedExpensesProvider: 'los gastos de tus grupos',
  settlementsProvider: 'los pagos de tus grupos',
  personDebtsProvider: 'tus deudas con otras personas',
  sharedGoalsProvider: 'tus metas compartidas',
};

/// "tus facturas", "tus facturas y tus movimientos"; con más de dos, "todo".
String _naming(Iterable<ProviderBase<Object?>> sources) {
  final names = [for (final s in sources) _names[s] ?? 'tu información'];
  return names.length > 2 ? 'todo' : names.toSet().join(' y ');
}

bool _failed(Object? v) => v is AsyncValue<Object?> && v.hasError;

/// Dice qué no se pudo actualizar y deja reintentar. Va en toda pantalla con
/// cifras, con las fuentes de donde salen: sin esto, lo de ayer se lee como lo
/// de hoy.
class FreshnessNotice extends ConsumerWidget {
  const FreshnessNotice(this.sources, {super.key});

  final List<ProviderBase<Object?>> sources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stale = <ProviderBase<Object?>, AsyncValue<Object?>>{
      for (final s in sources)
        if (ref.watch(s) case final AsyncValue<Object?> v
            when v.hasError && v.hasValue)
          s: v,
    };
    return StaleNotice(
      sources: stale.values.toList(),
      what: _naming(stale.keys),
      onRetry: () => retryAll(ref, stale.keys.toList()),
    );
  }
}

/// Cuántos días puede llevar un banco sin actualizarse antes de decirlo en
/// todas partes. El Inicio y Cuentas lo dicen desde el primero.
const int _behindDays = 7;

/// Dice qué banco dejó de actualizarse: lo que pasó después no está en la
/// pantalla, y un $0 no quiere decir que no se haya gastado. Va donde las
/// cifras salen de los movimientos.
class BehindNotice extends ConsumerWidget {
  const BehindNotice({super.key, this.scope});

  /// De qué parte de la plata son las cifras. Por defecto, la que se está
  /// viendo.
  final Scope? scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final part = scope ?? ref.watch<Scope>(scopeProvider);
    final behind = [
      for (final a
          in ref.watch(visibleAccountsProvider).value ?? const <Account>[])
        if (a.status == ConnectionStatus.needsReconnect &&
            a.ownership.visibleIn(part) &&
            daysBetween(a.lastSync, now) >= _behindDays)
          a,
    ];
    if (behind.isEmpty) return const SizedBox.shrink();
    final a = behind.first;
    final only = behind.length == 1;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: InlineNotice(
        tone: MessageTone.warning,
        title: only
            ? '${a.shortName} no se actualiza desde el '
                  '${Dates.day(a.lastSync, now)}'
            : '${behind.length} de tus cuentas no se están actualizando',
        message: 'Lo que pasó después no está aquí.',
        actionLabel: only ? 'Reconectar' : 'Ver tus cuentas',
        onAction: () => only
            ? unawaited(context.push(Routes.reconnect(a.id)))
            : context.go(Routes.accounts),
      ),
    );
  }
}

/// Vuelve a pedir lo que falló de [sources] y espera la respuesta. Devuelve
/// cómo se llama lo que sigue fallando, o `null` si ya está todo.
Future<String?> retryFailed(
  WidgetRef ref,
  List<ProviderBase<Object?>> sources, {
  Duration limit = const Duration(seconds: 15),
}) async {
  final failed = [
    for (final s in sources)
      if (_failed(ref.read(s))) s,
  ];
  if (failed.isEmpty) return null;
  retryAll(ref, failed);
  final subscriptions = <ProviderSubscription<Object?>>[];
  Future<void> answerOf(ProviderBase<Object?> s) {
    final done = Completer<void>();
    subscriptions.add(
      ref.listenManual(s, (_, v) {
        if (done.isCompleted) return;
        if (v is AsyncValue<Object?> && v.isLoading) return;
        done.complete();
      }, fireImmediately: true),
    );
    return done.future;
  }

  await Future.wait([for (final s in failed) answerOf(s)])
      .timeout(limit, onTimeout: () => const []);
  for (final s in subscriptions) {
    s.close();
  }
  final still = failed.where((s) => _failed(ref.read(s))).toList();
  return still.isEmpty ? null : _naming(still);
}
