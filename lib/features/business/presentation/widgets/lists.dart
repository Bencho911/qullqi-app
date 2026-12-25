import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Desde cuántas filas vale la pena un buscador.
const int searchFrom = 9;

/// Qué sigue, bajo la cifra de una lista: "Es una factura y vence en 4 días."
/// o "La primera de 3 vence en 4 días."
String nextDue(
  DateTime due, {
  required DateTime now,
  required int count,
  required String one,
  required String first,
}) {
  final when = Dates.dueLabel(due, now).toLowerCase();
  return count == 1 ? '$one y $when.' : '$first de $count $when.';
}

/// Un grupo de una lista larga: el título y sus filas, que se arman a medida
/// que se desplaza.
class SliverGroup extends StatelessWidget {
  const SliverGroup({
    required this.title,
    required this.count,
    required this.builder,
    super.key,
    this.first = false,
  });

  final String title;
  final int count;
  final Widget Function(int index) builder;

  /// Primer grupo de la pantalla: menos aire arriba.
  final bool first;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverToBoxAdapter(
        child: Section(
          title: title,
          count: count,
          first: first,
          children: const [],
        ),
      ),
      SliverList.separated(
        itemCount: count,
        itemBuilder: (_, i) => builder(i),
        separatorBuilder: (_, _) => const RowDivider(),
      ),
    ],
  );
}

/// El día en que vence algo, en un círculo: es lo que se busca en una lista
/// de pagos. En rojo, si ya se pasó.
class DueDay extends StatelessWidget {
  const DueDay(this.due, {required this.now, super.key, this.soonDays});

  final DateTime due;
  final DateTime now;

  /// Días para marcarlo como próximo. Solo para lo que uno debe pagar.
  final int? soonDays;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final days = daysBetween(now, due);
    return LeadingText(
      '${due.day}',
      tint: days < 0
          ? Tint(c.dangerInk, c.dangerSoft)
          : days <= (soonDays ?? -1)
          ? Tint(c.warning, c.warningSoft)
          : null,
    );
  }
}

/// La última actualización falló y se ve lo anterior: lo dice y deja
/// reintentar.
class StaleNotice extends StatelessWidget {
  const StaleNotice({
    required this.sources,
    required this.what,
    required this.onRetry,
    super.key,
  });

  final List<AsyncValue<Object?>> sources;

  /// "tus facturas".
  final String what;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => !anyStale(sources)
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: AppSpace.md),
          child: InlineNotice(
            icon: AppIcons.offline,
            title: 'No pudimos actualizar $what',
            message: 'Ves lo último que guardamos.',
            actionLabel: 'Reintentar',
            onAction: onRetry,
          ),
        );
}
