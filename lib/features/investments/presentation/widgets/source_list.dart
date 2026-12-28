import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/institution.dart' show namesBank;
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/domain/investment_source.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// Bancos y fondos para elegir. Los ya conectados no se conectan dos veces.
class SourceList extends ConsumerWidget {
  const SourceList({
    required this.query,
    required this.onQuery,
    required this.onPick,
    required this.onByHand,
    super.key,
  });

  final String query;
  final ValueChanged<String> onQuery;
  final ValueChanged<InvestmentSource> onPick;
  final void Function([String? place, InvestmentSource? source]) onByHand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = normalizeForSearch(query.trim());
    final found = InvestmentSources.all
        .where((s) => q.isEmpty || normalizeForSearch(s.name).contains(q))
        .toList();
    final ready = found.where((s) => s.available).toList();
    final later = found.where((s) => !s.available).toList();
    final investments =
        ref.watch(investmentsProvider).value ?? const <Investment>[];
    return AppPage(
      title: 'Conectar un banco o fondo',
      subtitle: 'Para ver tus inversiones. Inti no compra ni vende.',
      modal: true,
      children: [
        Padding(
          padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
          child: SearchField(
            hint: 'Busca tu banco o fondo',
            value: query,
            onChanged: onQuery,
          ),
        ),
        if (found.isEmpty) ...[
          Semantics(
            liveRegion: true,
            child: SectionNote('No encontramos «${query.trim()}».'),
          ),
          RowTile(
            leading: const LeadingIcon(AppIcons.edit),
            title: 'Agregar «${query.trim()}» a mano',
            subtitle: 'Llevas tú el valor y lo actualizas cuando quieras',
            onTap: () => onByHand(query.trim()),
          ),
        ],
        if (ready.isNotEmpty)
          RowGroup(
            children: [for (final s in ready) _source(context, s, investments)],
          ),
        if (later.isNotEmpty)
          Section(
            title: 'Todavía no se conectan',
            children: [
              RowGroup(
                children: [
                  for (final s in later)
                    SourceRow(
                      name: s.name,
                      badge: s.badge,
                      detail: 'Agrégala a mano',
                      onTap: () => onByHand(s.name, s),
                    ),
                ],
              ),
            ],
          ),
        if (found.isNotEmpty)
          Section(
            title: '¿No está el tuyo?',
            children: [
              RowTile(
                leading: const LeadingIcon(AppIcons.edit),
                title: 'Agregar una inversión a mano',
                subtitle: 'Cripto, una cooperativa u otro fondo',
                onTap: onByHand,
              ),
            ],
          ),
      ],
    );
  }

  Widget _source(
    BuildContext context,
    InvestmentSource s,
    List<Investment> investments,
  ) {
    final mine = investments.where(
      (i) => !i.isManual && i.institution == s.name,
    );
    final byHand = investments.any(
      (i) => i.isManual && namesBank(i.institution ?? '', s.name),
    );
    final expired = mine.where((i) => i.needsReconnect).firstOrNull;
    return SourceRow(
      name: s.name,
      badge: s.badge,
      detail: s.description,
      tag: expired != null
          ? const Tag('Permiso vencido', tone: TagTone.danger)
          : mine.isNotEmpty
          ? const Tag('Ya conectado', tone: TagTone.info)
          : byHand
          ? const Tag('La llevas a mano')
          : null,
      onTap: expired != null
          // Ahí mismo se reconecta.
          ? () => context.finishTo(Routes.investment(expired.id))
          : mine.isNotEmpty
          ? null
          : () => onPick(s),
    );
  }
}
