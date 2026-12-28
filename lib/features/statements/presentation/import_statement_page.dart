import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/domain/statement_table.dart';
import 'package:inti/features/statements/presentation/line_selection.dart';
import 'package:inti/features/statements/presentation/widgets/choose_step.dart';
import 'package:inti/features/statements/presentation/widgets/columns_page.dart';
import 'package:inti/features/statements/presentation/widgets/import_done.dart';
import 'package:inti/features/statements/presentation/widgets/review_step.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';

enum _Stage { choose, reading, columns, review, done }

/// Importar un extracto a una cuenta que se lleva a mano, o los meses de antes
/// de conectar el banco: elegir el archivo, revisar qué se leyó y traerlo.
///
/// Nada entra sin que la persona haya visto cómo se leyó. Si algo quedó mal se
/// corrige ahí mismo, y lo que ya se trajo se deshace de una vez.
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

  /// La clave del PDF: vive lo que dura esta pantalla y no se guarda.
  final TextEditingController _password = TextEditingController();
  bool _askedPassword = false;

  /// La última que no abrió.
  String? _rejected;

  /// Cuál lectura es la de ahora: si la persona dejó de esperar, lo que llegue
  /// después ya no cuenta.
  int _attempt = 0;

  /// De qué cuenta es lo que se está leyendo.
  late Account _target;
  late StatementReading _reading;
  LineSelection? _lines;

  /// El extracto se leyó al revés de como viene (una tarjeta), y la persona lo
  /// volteó.
  bool _reversed = false;
  bool _flipped = false;

  /// Todos son gastos o todos son ingresos, si el extracto trae de uno solo.
  StatementSide? _side;
  bool _askedSide = false;

  /// Cuántos van guardados.
  int _sent = 0;
  RequestKey _request = RequestKey();
  List<Transaction> _added = const [];
  late ImportSummary _summary;

  /// Los filtros de la lista de esa cuenta, para que no se olviden entre que se
  /// ponen y la lista se abre.
  ProviderSubscription<TransactionFilter>? _filter;

  @override
  void dispose() {
    _lines?.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _pick(Account? account) async {
    setState(() => _tried = true);
    if (account == null) return revealErrors(context);
    final StatementFile? file;
    try {
      file = await ref.read(statementPickerProvider).pick();
    } on StatementException catch (e) {
      return _fail(e.problem);
    } on Object {
      return _fail(StatementProblem.cannotOpen);
    }
    if (file == null || !mounted) return;
    _file = file;
    _password.clear();
    await _read(file, account);
  }

  Future<void> _read(
    StatementFile file,
    Account account, {
    String? password,
  }) async {
    final attempt = ++_attempt;
    _target = account;
    setState(() {
      _problem = null;
      _askedPassword = false;
      _stage = _Stage.reading;
    });
    try {
      final reading = await ref
          .read(statementReaderProvider)
          .read(file, password: password)
          .timeout(busyLimit);
      await _needExisting();
      if (!mounted || attempt != _attempt) return;
      // La clave ya hizo lo suyo.
      _password.clear();
      _open(reading);
    } on StatementException catch (e) {
      if (attempt != _attempt) return;
      if (e.problem == StatementProblem.wrongPassword) _rejected = password;
      _fail(e.problem);
    } on Object {
      if (attempt == _attempt) _fail(StatementProblem.failed);
    }
  }

  /// Espera a saber qué hay en Inti. Sin eso no se sigue: no se sabría qué se
  /// repite.
  Future<void> _needExisting() async {
    try {
      final now = ref.read(transactionsProvider);
      if (now.hasValue) return;
      if (now.hasError) ref.invalidate(transactionsProvider);
      await ref.read(transactionsProvider.future);
    } on Object {
      throw const StatementException(StatementProblem.cannotCompare);
    }
  }

  /// Muestra lo que se leyó. Si no se supo qué trae cada columna, primero se
  /// pregunta.
  void _open(StatementReading reading) {
    _reading = reading;
    if (!reading.sure || reading.lines.isEmpty) {
      setState(() => _stage = _Stage.columns);
      return;
    }
    _reversed = reading.reversedFor(card: _target.isCard);
    _flipped = false;
    _askedSide = false;
    // Si todos quedaron del mismo lado y el archivo no dice cuál, responde la
    // persona. Mientras tanto se comparan como gastos, que es lo de siempre.
    _side = !reading.oneSided || !(reading.saysSide || _reversed)
        ? null
        : (reading.lines.first.exact < 0) != _reversed
        ? StatementSide.expenses
        : StatementSide.incomes;
    _arrange(fresh: true);
    setState(() => _stage = _Stage.review);
  }

  /// Los renglones con los signos y la moneda que van, comparados con lo que ya
  /// hay. Lo que la persona marcó o quitó a mano se conserva, salvo que sea
  /// otra lectura ([fresh]).
  void _arrange({bool fresh = false}) {
    final a = _target;
    final lines = _reading.lines;
    final turn = _reading.oneSided
        ? (lines.first.exact < 0) == (_side == StatementSide.incomes)
        : _reversed != _flipped;
    // Lo que se acaba de deshacer puede no haber salido todavía de la lista.
    final undone = {for (final t in _added) t.id};
    final existing = ref.read(transactionsProvider).value ?? const [];
    final before = _lines;
    _lines = LineSelection(
      matchStatement(
        [for (final l in lines) (turn ? l.opposite : l).at(a.rate)],
        [
          for (final t in existing)
            if (!undone.contains(t.id)) t,
        ],
        a.id,
      ),
      choices: fresh ? const {} : before?.choices ?? const {},
      foreign: a.isForeign,
    );
    // En este cuadro todavía hay renglones que muestran los anteriores.
    if (before != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
    }
  }

  void _fail(StatementProblem problem) {
    if (!mounted) return;
    // Que tenga clave no es una falla: solo falta escribirla.
    if (problem != StatementProblem.protected) Haptics.failure();
    setState(() {
      _problem = problem;
      _stage = _Stage.choose;
    });
    if (problem == StatementProblem.wrongPassword) revealErrors(context);
  }

  void _unlock(Account? account) {
    if (account == null) {
      setState(() => _tried = true);
      return revealErrors(context);
    }
    final password = _password.text.trim();
    if (password.isEmpty) {
      setState(() => _askedPassword = true);
      return revealErrors(context);
    }
    unawaited(_read(_file!, account, password: password));
  }

  Future<void> _chooseColumns() async {
    final next = await Navigator.of(context).push(
      MaterialPageRoute<StatementReading>(
        builder: (context) => ColumnsPage(
          reading: _reading,
          currency: _target.currency,
          onUse: Navigator.of(context).pop,
        ),
      ),
    );
    if (next != null && mounted) _open(next);
  }

  Future<void> _import(LineSelection lines) async {
    if (_reading.oneSided && _side == null) {
      setState(() => _askedSide = true);
      return revealErrors(context);
    }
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
      () async => _added = await ref
          .read(statementImporterProvider)
          .import(
            _target,
            chosen,
            requestId: _request.of((_target.id, Object.hashAll(chosen))),
            onProgress: (n) {
              if (mounted) setState(() => _sent = n);
            },
          ),
      failed: 'No pudimos importar. No quedó ninguno: intenta de nuevo.',
      // Uno de un año entero toma más que un gasto.
      limit: busyLimit + Duration(seconds: chosen.length ~/ 50),
    );
    if (!ok || !mounted) return;
    Haptics.success();
    // Si se deshace y se vuelve a traer, es otro envío.
    _request = RequestKey();
    setState(() {
      _summary = ImportSummary.of(lines, _added);
      _stage = _Stage.done;
    });
  }

  /// Quita de una vez lo que se acaba de traer y vuelve a la revisión, con todo
  /// como estaba, por si solo había que corregir algo.
  Future<void> _undo() async {
    final count = _added.length;
    var owed = const <Invoice>[];
    final ok = await runBusy(
      () async => owed = await ref.read(businessLedgerProvider).removeMovements(
        [for (final t in _added) t.id],
      ),
      failed: 'No pudimos deshacerla. Los movimientos siguen ahí.',
    );
    if (!ok || !mounted) return;
    _arrange();
    setState(() {
      _added = const [];
      _stage = _Stage.review;
    });
    showToast(
      context,
      sentences([
        if (count == 1)
          'Quitamos el movimiento que habías traído'
        else
          'Quitamos los $count movimientos que habías traído',
        // Se había confirmado con uno de esos depósitos.
        for (final i in owed)
          'La factura ${i.number} vuelve a quedar pendiente',
      ]),
    );
  }

  /// Abre lo que se acaba de traer: su mes si es uno solo, o el historial. Es
  /// la lista de esa cuenta, así que no depende de si se está viendo lo
  /// personal o el negocio.
  void _seeMovements() {
    final provider = accountFilterProvider(_target.id);
    _filter ??= ref.listenManual(provider, (_, _) {});
    final months = {for (final t in _added) monthStart(t.date)};
    const all = TransactionFilter(range: DateRange.all);
    ref
        .read(provider.notifier)
        .set(
          months.length == 1
              ? all.toMonth(months.single, ref.read(nowProvider))
              : all,
        );
    unawaited(context.push(Routes.accountTransactions(_target.id)));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(visibleAccountsProvider);
    // Se pide desde ya: al leer el archivo hay que saber qué está repetido.
    ref.watch(transactionsProvider);
    final all = accounts.value ?? const <Account>[];
    final account = all.where((a) => a.id == _accountId).firstOrNull;
    final locked = switch (_problem) {
      StatementProblem.protected || StatementProblem.wrongPassword => _file,
      _ => null,
    };
    return DiscardGuard(
      dirty: _stage == _Stage.review || _stage == _Stage.columns,
      busy: busy,
      title: '¿Dejar la importación?',
      confirmLabel: 'Dejar la importación',
      message: 'No se trae ningún movimiento de este extracto.',
      child: StepSwitcher(
        step: _stage,
        child: switch (_stage) {
          _Stage.choose when accounts.hasValue && all.isEmpty =>
            const AppPage.sky(
              title: 'Importar extracto',
              modal: true,
              header: SizedBox.shrink(),
              children: [NoAccounts(why: 'Un extracto es de una cuenta.')],
            ),
          _Stage.choose => ChooseStep(
            accounts: accounts,
            account: account,
            missing: _tried && account == null,
            problem: _problem,
            locked: locked,
            password: _password,
            rejected: _rejected,
            askedPassword: _askedPassword,
            onAccount: () => _pickAccount(all, account),
            onFile: () => _pick(account),
            onUnlock: () => _unlock(account),
            onRetry: account == null || _file == null
                ? null
                : switch (_problem) {
                    StatementProblem.cannotCompare ||
                    StatementProblem.failed => () => _read(_file!, account),
                    _ => null,
                  },
          ),
          _Stage.reading => _ReadingStep(
            name: _file!.name,
            onGiveUp: () => setState(() {
              _attempt++;
              _stage = _Stage.choose;
            }),
          ),
          _Stage.columns => ColumnsPage(
            reading: _reading,
            currency: _target.currency,
            onUse: _open,
            onOther: () => setState(() => _stage = _Stage.choose),
          ),
          _Stage.review => ReviewStep(
            account: _target,
            reading: _reading,
            lines: _lines!,
            now: ref.watch(nowProvider),
            side: _side,
            asked: _askedSide,
            reversed: _reversed,
            flipped: _flipped,
            busy: busy,
            sent: _sent,
            onSide: (s) => setState(() {
              _side = s;
              _arrange();
            }),
            onFlip: () => setState(() {
              _flipped = !_flipped;
              _arrange();
            }),
            onColumns: _reading.table == null ? null : _chooseColumns,
            onImport: () => _import(_lines!),
            onOther: () => setState(() => _stage = _Stage.choose),
          ),
          _Stage.done => ImportDone(
            account: _target,
            summary: _summary,
            undoing: busy,
            onSee: _seeMovements,
            onUndo: _undo,
          ),
        },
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

class _ReadingStep extends StatelessWidget {
  const _ReadingStep({required this.name, required this.onGiveUp});

  final String name;
  final VoidCallback onGiveUp;

  /// "Extracto_Cuenta_Ahorros_Octubre.pdf" puede bajar de línea en cada "_", y
  /// no a mitad de una palabra.
  String get _breakable =>
      name.replaceAllMapped(RegExp(r'[_.\-]'), (m) => '${m[0]}\u200B');

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Importar extracto',
    showTitle: false,
    modal: true,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: AppSpace.xxl * 2),
        child: BusyView(
          title: 'Leyendo tu extracto',
          message: _breakable,
          onGiveUp: onGiveUp,
        ),
      ),
    ],
  );
}
