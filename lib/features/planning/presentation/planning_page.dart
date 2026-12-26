import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/shell/tab_page.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/planning/presentation/budgets_section.dart';
import 'package:inti/features/planning/presentation/goals_section.dart';
import 'package:inti/features/planning/presentation/payments_section.dart';
import 'package:inti/features/planning/presentation/planning_controller.dart';

/// Planes: qué viene por pagar, cuánto queda por gastar y para qué se ahorra.
///
/// La sección abierta vive en la dirección: elegir otra navega.
class PlanningPage extends ConsumerStatefulWidget {
  const PlanningPage({super.key, this.section});

  /// Lo que trae la dirección (`?seccion=metas`).
  final String? section;

  @override
  ConsumerState<PlanningPage> createState() => _PlanningPageState();
}

class _PlanningPageState extends ConsumerState<PlanningPage> {
  late PlanningSection _section =
      PlanningSection.of(widget.section) ?? PlanningSection.payments;

  @override
  void didUpdateWidget(PlanningPage old) {
    super.didUpdateWidget(old);
    // Tocar otra vez la pestaña abre Planes sin sección: se queda la que había.
    final next = PlanningSection.of(widget.section) ?? _section;
    if (next == _section) return;
    _section = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scroll = PrimaryScrollController.maybeOf(context);
      if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final (header, content) = switch (_section) {
      PlanningSection.payments => (
        const PaymentsHeader(),
        const PaymentsSliver(),
      ),
      PlanningSection.budgets => (const BudgetsHeader(), const BudgetsSliver()),
      PlanningSection.goals => (const GoalsHeader(), const GoalsSliver()),
    };
    return TabPage(
      title: 'Planes',
      compactScope: true,
      onRefresh: () => refreshAccounts(
        context,
        ref,
        sources: {...homeSources, ...budgetSources, ...goalSources}.toList(),
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: AppSpace.side.copyWith(
              top: AppSpace.xxs,
              bottom: AppSpace.md,
            ),
            child: Segmented<PlanningSection>(
              label: 'Parte de Planes',
              onSky: true,
              options: [
                for (final s in PlanningSection.values) Choice(s, s.label),
              ],
              selected: _section,
              onSelected: (s) => context.go(s.route),
            ),
          ),
          header,
        ],
      ),
      slivers: [content],
    );
  }
}
