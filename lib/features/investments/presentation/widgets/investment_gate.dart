import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/widgets/sky_skeleton.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// Pantalla de una inversión que todavía no se puede mostrar: carga, no se
/// pudo cargar o ya no está.
class InvestmentGate extends ConsumerWidget {
  const InvestmentGate({
    required this.title,
    required this.investments,
    super.key,
    this.modal = false,
  });

  final String title;
  final AsyncValue<List<Investment>> investments;
  final bool modal;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage.sky(
    title: title,
    modal: modal,
    header: investments.hasValue || investments.hasError
        ? const SizedBox.shrink()
        : const SkySkeleton(identity: true, parts: true),
    children: [
      AsyncView(
        value: investments,
        what: 'esta inversión',
        onRetry: () => ref.invalidate(investmentsProvider),
        loading: const LoadingRows(),
        builder: (_) => StateView(
          mood: StateMood.nothing,
          title: 'Esta inversión ya no está en Inti',
          message: 'Puede que la hayas quitado.',
          actionLabel: 'Ver tus inversiones',
          onAction: () => context.pushReplacement(Routes.investments),
        ),
      ),
    ],
  );
}
