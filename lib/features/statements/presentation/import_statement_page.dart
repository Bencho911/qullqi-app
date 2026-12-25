import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/presentation/line_selection.dart';
import 'package:inti/features/statements/presentation/widgets/import_done.dart';
import 'package:inti/features/statements/presentation/widgets/statement_lines.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/list_states.dart';
import 'package:inti/features/transactions/presentation/widgets/step_switcher.dart';

enum _Stage { choose, reading, review, done }

/// Importar un extracto a una cuenta que se lleva a mano, o los meses de antes
/// de conectar el banco: elegir el archivo, revisar qué se trae y traerlo.
class ImportStatementPage extends ConsumerStatefulWidget {
  const ImportStatementPage({super.key, this.accountId});

  /// Cuenta ya elegida (al abrir desde su detalle).
  final String? accountId;

  @override
  ConsumerState<ImportStatementPage> createState() =>
      _ImportStatementPageState();
}

class _ImportStatementPageState extends ConsumerState<ImportStatementPage>
    with BusyAction {
  _Stage _stage = _Stage.choose;
  late String? _accountId = widget.accountId;
  bool _tried = false;
  StatementProblem? _problem;

  /// El último que se eligió: para volver a intentar sin buscarlo otra vez.
  StatementFile? _file;
  LineSelection? _lines;

  /// Cuántos van guardados.
  int _sent = 0;
  late ImportSummary _summary;

  @override
  void dispose() {
    _lines?.dispose();
    super.dispose();
  }

  Future<void> _pick(Account? account) async {
    setState(() {
      _tried = true;
      _problem = null;
    });
    if (account == null) return revealErrors(context);
    final StatementFile? file;
    try {
      file = await ref.read(statementPickerProvider).pick();
    } on Object {
      return _fail(StatementProblem.cannotOpen);
    }
    if (file == null || !mounted) return;
    _file = file;
    await _read(file, account);
  }

  Future<void> _read(StatementFile file, Account account) async {
    setState(() {
      _problem = null;
      _stage = _Stage.reading;
    });
    try {
      final lines = await ref.read(statementReaderProvider).read(file);
      final found = LineSelection(
        matchStatement(lines, await _existing(), account.id),
      );
      if (!mounted) return found.dispose();
      setState(() {
        _lines?.dispose();
        _lines = found;
        _stage = _Stage.review;
      });
    } on StatementException catch (e) {
      _fail(e.problem);
    } on Object {
      _fail(StatementProblem.failed);
    }
  }

  /// Lo que ya hay en Inti. Sin eso no se sigue: no se sabría qué se repite.
  Future<List<Transaction>> _existing() async {
    try {
      final now = ref.read(transactionsProvider);
      if (now.hasValue) return now.requireValue;
      if (now.hasError) ref.invalidate(transactionsProvider);
      return await ref.read(transactionsProvider.future);
    } on Object {
      throw const StatementException(StatementProblem.cannotCompare);
    }
  }

  void _fail(StatementProblem problem) {
    if (!mounted) return;
    Haptics.failure();
    setState(() {
      _problem = problem;
      _stage = _Stage.choose;
    });
  }

  Future<void> _import(Account account, LineSelection lines) async {
    final chosen = lines.chosen;
    if (chosen.isEmpty) {
      Haptics.reject();
      showToast(
        context,
        'Marca al menos un movimiento para importar.',
        kind: ToastKind.info,
      );
      return;
    }
    setState(() => _sent = 0);
    final ok = await runBusy(
      () => ref
          .read(statementImporterProvider)
          .import(
            account,
            chosen,
            onProgress: (n) {
              if (mounted) setState(() => _sent = n);
            },
          ),
      failed: 'No pudimos importar. No quedó ninguno: intenta de nuevo.',
    );
    if (!ok || !mounted) return;
    Haptics.success();
    setState(() {
      _summary = ImportSummary.of(lines);
      _stage = _Stage.done;
    });
  }

  /// Lleva a lo que se acaba de traer: su mes si es uno solo, o el historial.
  void _seeMovements(Account account) {
    final months = {for (final l in _lines!.chosen) monthStart(l.date)};
    ref
        .read(transactionFilterProvider.notifier)
        .set(
          months.length == 1
              ? TransactionFilter(
                  month: months.single,
                  accountIds: {account.id},
                )
              : TransactionFilter(
                  range: DateRange.all,
                  accountIds: {account.id},
                ),
        );
    context.go(Routes.transactions);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    // Se pide desde ya: al leer el archivo hay que saber qué está repetido.
    ref.watch(transactionsProvider);
    final all = accounts.value ?? const <Account>[];
    final account = all.where((a) => a.id == _accountId).firstOrNull;
    return PopScope(
      // Mientras se guardan no se puede salir a medias.
      canPop: !busy,
      child: DiscardGuard(
        dirty: _stage == _Stage.review && !busy,
        title: '¿Dejar la importación?',
        confirmLabel: 'Dejar la importación',
        message: 'No se trae ningún movimiento de este extracto.',
        child: StepSwitcher(
          step: _stage,
          child: switch (_stage) {
            _Stage.choose => _Choose(
              accounts: accounts,
              account: account,
              missing: _tried && account == null,
              problem: _problem,
              onAccount: () => _pickAccount(all, account),
              onFile: () => _pick(account),
              onRetry:
                  _problem == StatementProblem.cannotCompare &&
                      account != null &&
                      _file != null
                  ? () => _read(_file!, account)
                  : null,
            ),
            _Stage.reading => _Reading(name: _file!.name),
            _Stage.review => _Review(
              account: account!,
              lines: _lines!,
              busy: busy,
              sent: _sent,
              onImport: () => _import(account, _lines!),
              onOther: () => setState(() => _stage = _Stage.choose),
            ),
            _Stage.done => ImportDone(
              account: account!,
              summary: _summary,
              onSee: () => _seeMovements(account),
            ),
          },
        ),
      ),
    );
  }

  Future<void> _pickAccount(List<Account> all, Account? current) async {
    final id = await pickAccount(
      context,
      title: '¿De qué cuenta es?',
      accounts: all,
      selected: current?.id,
    );
    if (id != null && mounted) setState(() => _accountId = id);
  }
}

/// La cuenta y el archivo, con lo que hace falta saber para no fallar.
class _Choose extends ConsumerWidget {
  const _Choose({
    required this.accounts,
    required this.account,
    required this.missing,
    required this.problem,
    required this.onAccount,
    required this.onFile,
    required this.onRetry,
  });

  final AsyncValue<List<Account>> accounts;
  final Account? account;

  /// Se intentó seguir sin elegir la cuenta.
  final bool missing;
  final StatementProblem? problem;
  final VoidCallback onAccount;
  final VoidCallback onFile;

  /// Volver a intentar con el mismo archivo.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = problem;
    return AppPage(
      title: 'Importar extracto',
      subtitle:
          'Trae lo que pasó antes de conectar el banco, o lo de una cuenta que '
          'llevas a mano.',
      modal: true,
      footer: ActionBar(
        primary: AppButton(
          label: 'Elegir archivo',
          icon: AppIcons.import,
          onPressed: onFile,
        ),
      ),
      children: [
        if (p != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: Semantics(
              liveRegion: true,
              child: InlineNotice(
                tone: MessageTone.danger,
                title: p.title,
                message: p.message,
                actionLabel: onRetry == null ? null : 'Intentar de nuevo',
                onAction: onRetry,
              ),
            ),
          ),
        AsyncView(
          value: accounts,
          what: 'tus cuentas',
          onRetry: () => ref.invalidate(accountsProvider),
          loading: const SkeletonRows(count: 1),
          builder: (all) => all.isEmpty
              ? const NoAccounts(why: 'Un extracto es de una cuenta.')
              : AccountField(
                  label: '¿De qué cuenta es?',
                  account: account,
                  error: missing
                      ? 'Elige a qué cuenta pertenece el extracto.'
                      : null,
                  onTap: onAccount,
                ),
        ),
        const Section(
          title: 'Qué archivo sirve',
          children: [
            RowGroup(
              children: [
                RowTile(
                  leading: LeadingIcon(AppIcons.summary),
                  title: 'PDF',
                  subtitle: 'El extracto del mes, sin clave',
                ),
                RowTile(
                  leading: LeadingIcon(AppIcons.table),
                  title: 'Excel o CSV',
                  subtitle: 'La lista de movimientos que descargas del banco',
                ),
              ],
            ),
            SectionNote(
              'Hasta 10 MB. Lo encuentras en la página o la app de tu banco, '
              'en Extractos o en Movimientos.',
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        const TrustNote(
          'Solo leemos los movimientos. El archivo no se guarda.',
        ),
      ],
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Importar extracto',
    showTitle: false,
    modal: true,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: AppSpace.xxl * 2),
        child: BusyView(title: 'Leyendo tu extracto', message: name),
      ),
    ],
  );
}

/// Qué se va a traer. Los repetidos vienen sin marcar.
class _Review extends StatelessWidget {
  const _Review({
    required this.account,
    required this.lines,
    required this.busy,
    required this.sent,
    required this.onImport,
    required this.onOther,
  });

  final Account account;
  final LineSelection lines;
  final bool busy;
  final int sent;
  final VoidCallback onImport;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) {
    final n = lines.candidates.length;
    final from = lines.candidates.last.line.date;
    final to = lines.candidates.first.line.date;
    final start = monthStart(from) == monthStart(to)
        ? '${from.day}'
        : Dates.dayMonth(from);
    final dates = from == to
        ? 'del ${Dates.dayMonth(to)}'
        : 'del $start al ${Dates.dayMonth(to)}';
    final repeated = switch (lines.duplicates) {
      0 => 'Ninguno estaba en Inti.',
      1 => 'Uno ya estaba en Inti y viene sin marcar.',
      final d when d == n => 'Todos estaban ya en Inti.',
      final d => '$d ya estaban en Inti y vienen sin marcar.',
    };
    return AppPage(
      title: 'Encontramos ${movementsLabel(n)}',
      subtitle: 'De ${account.shortName}, $dates. $repeated',
      modal: true,
      footer: ValueListenableBuilder(
        valueListenable: lines.count,
        builder: (context, count, _) => ActionBar(
          primary: AppButton(
            label: count == 0 ? 'Importar' : 'Importar $count',
            loading: busy,
            loadingLabel: 'Importando $sent de $count…',
            onPressed: onImport,
          ),
        ),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: ValueListenableBuilder(
            valueListenable: lines.count,
            builder: (context, count, _) => SectionTitle(
              '$count por traer',
              action: count > 0 ? 'Quitar todos' : 'Marcar los nuevos',
              onAction: busy
                  ? null
                  : count > 0
                  ? lines.clear
                  : lines.markFresh,
            ),
          ),
        ),
        StatementLines(selection: lines, enabled: !busy),
        SliverToBoxAdapter(
          child: Column(
            children: [
              SectionNote(
                'El saldo de ${account.shortName} no cambia: el extracto '
                'cuenta lo que ya pasó.',
                padding: AppSpace.side.copyWith(top: AppSpace.md),
              ),
              AppButton.text(
                label: 'Elegir otro archivo',
                onPressed: busy ? null : onOther,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
