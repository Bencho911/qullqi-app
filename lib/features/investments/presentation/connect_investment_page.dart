import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/scope/ownership_field.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart'
    show ConnectionFailure;
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/domain/investment_source.dart';
import 'package:inti/features/investments/presentation/add_investment_page.dart';
import 'package:inti/features/investments/presentation/widgets/investment_row.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

enum _Step { pick, consent, connecting, done, failed, manual }

/// Conectar un banco o fondo donde hay inversiones: elegirlo, entender el
/// permiso y ver qué se trajo. Es solo para ver: Inti no compra ni vende.
class ConnectInvestmentPage extends ConsumerStatefulWidget {
  const ConnectInvestmentPage({super.key});

  @override
  ConsumerState<ConnectInvestmentPage> createState() =>
      _ConnectInvestmentPageState();
}

class _ConnectInvestmentPageState extends ConsumerState<ConnectInvestmentPage> {
  _Step _step = _Step.pick;
  InvestmentSource? _source;
  String _query = '';

  /// Nombre para agregarla a mano, si no se puede conectar.
  String? _place;

  /// Empieza en la parte que se está viendo.
  late Ownership _ownership = ref.read(scopeProvider) == Scope.business
      ? Ownership.business
      : Ownership.personal;
  bool _accepted = false;
  bool _tried = false;

  /// Lo que dijo el banco al fallar; `null` si no fue el banco.
  String? _sourceError;
  List<Investment> _created = const [];

  void _choose(InvestmentSource source) => setState(() {
    _source = source;
    _accepted = false;
    _tried = false;
    _step = _Step.consent;
  });

  void _byHand([String? place]) => setState(() {
    _place = place;
    _step = _Step.manual;
  });

  void _backToList() => setState(() => _step = _Step.pick);

  Future<void> _connect() async {
    // Un segundo toque no abre otra conexión.
    if (_step == _Step.connecting) return;
    if (!_accepted) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    final source = _source!;
    setState(() {
      _step = _Step.connecting;
      _sourceError = null;
    });
    try {
      _created = await ref
          .read(investmentsRepositoryProvider)
          .connect(source, ownership: _ownership);
      _finish(_Step.done, 'Listo. Conectamos ${source.name}');
    } on ConnectionFailure catch (e) {
      _sourceError = e.message;
      _finish(_Step.failed, 'No pudimos conectar ${source.name}');
    } on Object {
      _finish(_Step.failed, 'No pudimos conectar ${source.name}');
    }
  }

  void _finish(_Step step, String spoken) {
    if (!mounted) return;
    step == _Step.done ? Haptics.success() : Haptics.failure();
    setState(() => _step = step);
    announceStep(context, spoken);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Mientras responde no se sale; desde el permiso, "atrás" vuelve a la
      // lista.
      canPop: _step != _Step.connecting && _step != _Step.consent,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step == _Step.consent) _backToList();
      },
      child: KeyedSubtree(key: ValueKey(_step), child: _body()),
    );
  }

  Widget _body() {
    final name = _source?.name ?? '';
    return switch (_step) {
      _Step.pick => _SourceList(
        query: _query,
        onQuery: (q) => setState(() => _query = q),
        onPick: _choose,
        onByHand: _byHand,
      ),
      _Step.consent => AppPage(
        title: 'Conectar $name',
        subtitle:
            'Inti le pide permiso a $name para mostrarte tus inversiones.',
        footer: ActionBar(
          primary: AppButton(label: 'Conectar $name', onPressed: _connect),
        ),
        children: [
          const PermissionFacts(
            sees: 'Qué tienes invertido, cuánto vale y cuándo vence.',
            cannot: 'Ver tu clave, comprar, vender ni mover tu plata.',
            revoke: 'En la inversión, abajo, toca "Quitar". Cuando quieras.',
          ),
          const SizedBox(height: AppSpace.lg),
          OwnershipField(
            value: _ownership,
            onChanged: (o) => setState(() => _ownership = o),
          ),
          const SizedBox(height: AppSpace.xs),
          ConsentField(
            source: name,
            value: _accepted,
            onChanged: (v) => setState(() => _accepted = v),
            error: _tried && !_accepted
                ? 'Marca la autorización para continuar.'
                : null,
          ),
        ],
      ),
      _Step.connecting => ConnectWait(source: name),
      _Step.done => _Done(
        source: name,
        created: _created,
        onAnother: _backToList,
      ),
      _Step.failed => ConnectOutcome(
        state: StateView(
          mood: StateMood.error,
          title: 'No pudimos conectar $name',
          message:
              '${_sourceError ?? 'Puede ser tu internet o una falla nuestra.'} '
              'No se guardó nada.',
          actionLabel: 'Reintentar',
          onAction: _connect,
          secondaryLabel: 'Agregarla a mano',
          onSecondary: () => _byHand(name),
        ),
      ),
      _Step.manual => AddInvestmentPage(
        place: _place,
        kind: _source?.name == _place ? _source?.kinds.first : null,
        ownership: _ownership,
      ),
    };
  }
}

/// Bancos y fondos para elegir. Los ya conectados no se conectan dos veces.
class _SourceList extends ConsumerWidget {
  const _SourceList({
    required this.query,
    required this.onQuery,
    required this.onPick,
    required this.onByHand,
  });

  final String query;
  final ValueChanged<String> onQuery;
  final ValueChanged<InvestmentSource> onPick;
  final void Function([String? place]) onByHand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = normalizeForSearch(query.trim());
    final found = InvestmentSources.all
        .where((s) => q.isEmpty || normalizeForSearch(s.name).contains(q))
        .toList();
    final ready = found.where((s) => s.available).toList();
    final later = found.where((s) => !s.available).toList();
    final linked =
        (ref.watch(investmentsProvider).value ?? const <Investment>[])
            .where((i) => !i.isManual)
            .toList();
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
            children: [
              for (final s in ready)
                _source(
                  context,
                  s,
                  linked.where((i) => i.institution == s.name).toList(),
                ),
            ],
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
                      onTap: () => onByHand(s.name),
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
    List<Investment> mine,
  ) {
    final expired = mine.where((i) => i.needsReconnect).firstOrNull;
    return SourceRow(
      name: s.name,
      badge: s.badge,
      detail: s.description,
      tag: expired != null
          ? const Tag('Permiso vencido', tone: TagTone.danger)
          : mine.isNotEmpty
          ? const Tag('Ya conectado', tone: TagTone.info)
          : null,
      onTap: expired != null
          // Ahí mismo se reconecta.
          ? () => context.pushReplacement(Routes.investment(expired.id))
          : mine.isNotEmpty
          ? null
          : () => onPick(s),
    );
  }
}

/// Lo que se trajo, como se ve desde ahora.
class _Done extends ConsumerWidget {
  const _Done({
    required this.source,
    required this.created,
    required this.onAnother,
  });

  final String source;
  final List<Investment> created;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = created.length;
    final now = ref.watch(nowProvider);
    return ConnectOutcome(
      state: StateView(
        mood: StateMood.success,
        title: 'Conectamos $source',
        message: n == 1
            ? 'Trajimos 1 inversión. Ya cuenta en tu patrimonio.'
            : 'Trajimos $n inversiones. Ya cuentan en tu patrimonio.',
        extra: RowGroup(
          children: [
            for (final i in created)
              InvestmentRow(
                investment: i,
                now: now,
                showOwnership: false,
                onTap: () => context.pushReplacement(Routes.investment(i.id)),
              ),
          ],
        ),
        actionLabel: 'Listo',
        onAction: () => context.pop(),
        secondaryLabel: 'Conectar otro',
        onSecondary: onAnother,
      ),
    );
  }
}
