import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// Los bancos para elegir, con buscador. El que no se puede conectar se agrega
/// a mano desde aquí mismo, sin volver a escribir su nombre.
class InstitutionList extends ConsumerWidget {
  const InstitutionList({
    required this.query,
    required this.onQuery,
    required this.onPick,
    required this.onByHand,
    super.key,
  });

  final String query;
  final ValueChanged<String> onQuery;
  final ValueChanged<Institution> onPick;

  /// Agregar a mano un banco de la lista, o uno que solo se sabe cómo se
  /// llama.
  final void Function({Institution? bank, String? name}) onByHand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = normalizeForSearch(query.trim());
    final found = Institutions.all
        .where((i) => q.isEmpty || normalizeForSearch(i.name).contains(q))
        .toList();
    final ready = found.where((i) => i.available).toList();
    final later = found.where((i) => !i.available).toList();
    final linked = (ref.watch(accountsProvider).value ?? const <Account>[])
        .where((a) => !a.isManual)
        .toList();
    return AppPage(
      title: 'Conectar un banco',
      subtitle: 'O una billetera. Inti nunca te pide la clave.',
      modal: true,
      children: [
        Padding(
          padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
          child: SearchField(
            hint: 'Busca tu banco o billetera',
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
            subtitle: 'Llevas tú el saldo, con lo que registras',
            onTap: () => onByHand(name: query.trim()),
          ),
        ],
        if (ready.isNotEmpty)
          RowGroup(
            children: [
              for (final i in ready)
                _bank(
                  context,
                  i,
                  linked.where((a) => a.institution == i.name).toList(),
                ),
            ],
          ),
        if (later.isNotEmpty)
          Section(
            title: 'Todavía no se conectan',
            children: [
              RowGroup(
                children: [
                  for (final i in later)
                    SourceRow(
                      name: i.name,
                      badge: i.badge,
                      detail: 'Agrégala a mano',
                      onTap: () => onByHand(bank: i, name: i.name),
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
                title: 'Agregar una cuenta a mano',
                subtitle: 'Efectivo, una cooperativa u otro banco',
                onTap: onByHand,
              ),
            ],
          ),
      ],
    );
  }

  Widget _bank(BuildContext context, Institution i, List<Account> mine) {
    final expired = mine
        .where((a) => a.status == ConnectionStatus.needsReconnect)
        .firstOrNull;
    return SourceRow(
      name: i.name,
      badge: i.badge,
      detail: i.description,
      tag: expired != null
          ? const Tag('Permiso vencido', tone: TagTone.danger)
          : mine.isNotEmpty
          ? const Tag('Ya conectado', tone: TagTone.info)
          : null,
      // Con el permiso vencido se renueva: conectar otra vez la duplicaría.
      onTap: expired != null
          ? () => context.pushReplacement(Routes.reconnect(expired.id))
          : () => onPick(i),
    );
  }
}
