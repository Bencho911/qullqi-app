import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';

/// "1 movimiento", "12 movimientos".
String movementsLabel(int n) => n == 1 ? '1 movimiento' : '$n movimientos';

/// Cuántos encontró el buscador y cuánto suman. La cifra de arriba no cambia al
/// buscar; con los filtros sí, y por eso aquí no se repite.
class ListResults extends StatelessWidget {
  const ListResults({required this.view, super.key});

  final TransactionsView view;

  String get _line {
    final t = view.totals;
    final count = movementsLabel(view.count);
    final sums = [
      if (t.expense > 0) 'gastaste ${Cop.format(t.expense)}',
      if (t.income > 0) 'entraron ${Cop.format(t.income)}',
      if (t.moved > 0) 'pasaste ${Cop.format(t.moved)} entre tus cuentas',
    ];
    if (sums.isEmpty) {
      return '$count por revisar, por ${Cop.format(t.toReview)}.';
    }
    if (t.toReviewCount > 0) sums.add('quedan ${t.toReviewCount} por revisar');
    final last = sums.removeLast();
    return sums.isEmpty
        ? '$count: $last.'
        : '$count: ${sums.join(', ')} y $last.';
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: AppSpace.side.copyWith(top: AppSpace.sm),
        child: Text(
          line,
          semanticsLabel: Cop.spokenIn(line),
          style: AppTypography.small.copyWith(color: context.colors.inkMuted),
        ),
      ),
    );
  }
}

/// La lista vacía: no es lo mismo un mes que apenas empieza que una búsqueda
/// sin resultados. Cada una tiene su salida.
class ListNothing extends StatelessWidget {
  const ListNothing({
    required this.view,
    required this.onFilter,
    super.key,
    this.scope = Scope.all,
    this.onAll,
  });

  final TransactionsView view;
  final ValueChanged<TransactionFilter> onFilter;

  /// Qué parte de la plata se está viendo.
  final Scope scope;

  /// Pasa a ver todo. Si lo que se busca está en la otra parte, es la salida.
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) {
    final f = view.filter;
    final flow = view.flow;
    final name = flow.name;
    final query = f.query.trim();
    final earlier = f.isPartial ? null : view.earlier;
    final more = view.elsewhere;
    final filtered = f.narrows || f.range != DateRange.month;
    // Cómo volver a ver algo. Sin filtros puestos, lo único que sobra es la
    // búsqueda.
    final clear = !f.isPartial
        ? null
        : filtered
        ? ('Quitar filtros', f.cleared)
        : ('Borrar búsqueda', f.copyWith(query: ''));

    if (onAll != null && view.hidden > 0) {
      final where = scope.label;
      final what = query.isNotEmpty
          ? 'nada que diga «$query»'
          : f.isPartial
          ? 'nada con estos filtros'
          : 'nada en $name';
      return _Message(
        title: 'En $where no hay $what',
        message: switch ((view.hidden, scope)) {
          (1, Scope.personal) => 'En Todo hay 1: es del negocio.',
          (1, _) => 'En Todo hay 1: es personal.',
          (final n, Scope.personal) => 'En Todo hay $n: son del negocio.',
          (final n, _) => 'En Todo hay $n: son personales.',
        },
        actionLabel: 'Ver Todo',
        onAction: onAll!,
        secondaryLabel:
            clear?.$1 ??
            (earlier == null
                ? null
                : 'Ver ${Dates.monthOf(earlier, view.now)}'),
        onSecondary: () => onFilter(clear?.$2 ?? f.toMonth(earlier!, view.now)),
      );
    }
    if (clear == null) {
      final current = flow.today != null;
      return _Message(
        title: current ? 'Aún nada en $name' : 'Nada en $name',
        message: current
            ? 'Lo que gastes o recibas aparece aquí, día por día.'
            : 'No quedó ningún movimiento.',
        actionLabel: earlier == null
            ? 'Registrar gasto'
            : 'Ver ${Dates.monthOf(earlier, view.now)}',
        onAction: earlier == null
            ? () => context.push(Routes.addExpense)
            : () => onFilter(f.toMonth(earlier, view.now)),
      );
    }
    final (clearLabel, cleared) = clear;
    return _Message(
      title: query.isEmpty
          ? 'Nada con estos filtros'
          : 'Nada coincide con «$query»',
      message: more > 0
          ? 'En $name no hay. Hay $more en otras fechas.'
          : filtered
          ? 'Quita un filtro o busca otra palabra.'
          : 'Busca una parte del nombre, la cuenta o el valor.',
      actionLabel: more > 0 ? 'Buscar en todas las fechas' : clearLabel,
      onAction: () =>
          onFilter(more > 0 ? f.copyWith(range: DateRange.all) : cleared),
      secondaryLabel: more > 0 ? clearLabel : null,
      onSecondary: () => onFilter(cleared),
    );
  }
}

/// Mensaje en el lugar de la lista. Sin dibujo: arriba ya está el paisaje del
/// mes.
class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            // Aparece al escribir, sin que nadie toque nada.
            liveRegion: true,
            header: true,
            child: Text(
              title,
              style: AppTypography.heading.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
          Text(message, style: AppTypography.body.copyWith(color: c.inkMuted)),
          const SizedBox(height: AppSpace.lg),
          AppButton.secondary(label: actionLabel, onPressed: onAction),
          if (secondaryLabel != null) ...[
            const SizedBox(height: AppSpace.xxs),
            AppButton.text(
              label: secondaryLabel!,
              expand: true,
              onPressed: onSecondary,
            ),
          ],
        ],
      ),
    );
  }
}

/// Al final de la lista: hacia dónde seguir, sin volver arriba.
class ListEnd extends StatelessWidget {
  const ListEnd({required this.view, required this.onFilter, super.key});

  final TransactionsView view;
  final ValueChanged<TransactionFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final f = view.filter;
    final earlier = f.range == DateRange.month ? view.earlier : null;
    final (text, action, next) = switch (view) {
      _ when f.isPartial && view.elsewhere > 0 => (
        'En otras fechas hay ${view.elsewhere} más',
        'Ver todas las fechas',
        f.copyWith(range: DateRange.all),
      ),
      _ when f.isPartial => (null, null, null),
      _ => (
        '${movementsLabel(view.count)} en ${view.flow.name}',
        earlier == null ? null : 'Ver ${Dates.monthOf(earlier, view.now)}',
        earlier == null ? null : f.toMonth(earlier, view.now),
      ),
    };
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.lg),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppTypography.small.copyWith(color: context.colors.inkMuted),
          ),
          if (action != null)
            AppButton.text(
              label: action,
              onPressed: () {
                onFilter(next!);
                // Otro mes empieza arriba, donde dice cuál es.
                Scrollable.of(context).position.jumpTo(0);
              },
            ),
        ],
      ),
    );
  }
}
