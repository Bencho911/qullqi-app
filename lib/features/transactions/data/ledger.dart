import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Registra movimientos y mantiene los saldos coherentes: cada gasto, ingreso,
/// traslado o borrado se refleja en las cuentas que toca.
///
/// Cada operación queda completa o no queda, y pedir dos veces lo mismo (un
/// doble toque en "Deshacer") no mueve la plata dos veces. Todas parten de lo
/// que hay guardado y no de lo que se veía: un cambio no borra otro.
abstract interface class Ledger {
  /// Guarda un gasto o ingreso registrado a mano y ajusta el saldo. Sin [date]
  /// fue ahora mismo.
  ///
  /// [requestId] es el número del envío (ver `RequestKey`): si la respuesta se
  /// perdió y la persona vuelve a intentarlo, no queda dos veces.
  Future<Transaction> record({
    required TransactionKind kind,
    required int amount,
    required String accountId,
    required String categoryId,
    required Ownership ownership,
    String? title,
    String? note,
    DateTime? date,
    String? requestId,
  });

  /// Lo que cambió de [before] a [after] (la categoría, si fue un traslado, a
  /// dónde llegó, el valor que un aviso trajo mal), y nada más: si entre tanto
  /// le cambió otra cosa (una nota, de quién es), esa se queda. Con los dos al
  /// revés, lo deshace.
  ///
  /// Falla si ya no aplica: ponerle categoría a lo que se volvió un traslado.
  Future<void> change(Transaction before, Transaction after);

  /// Aplica [change] a los de [ids], como estén ahora, en un solo envío. Es
  /// para lo que no mueve saldos: la categoría, o si son personales o del
  /// negocio.
  Future<void> editAll(
    Iterable<String> ids,
    Transaction Function(Transaction t) change,
  );

  /// Borra un movimiento y deja los saldos como si nunca se hubiera anotado.
  /// Uno importado de un extracto nunca los movió: solo se borra.
  Future<void> remove(Transaction tx);

  /// Borra muchos de una sola vez (lo que trajo un extracto): todos o ninguno.
  Future<void> removeAll(Iterable<String> ids);

  /// Deshace [remove]: el mismo movimiento vuelve, con su efecto en el saldo.
  Future<void> restore(Transaction tx);
}

/// Lo que un movimiento le hace al saldo de una cuenta.
typedef _Effect = ({String id, String accountId, int delta});

/// El libro sin servidor: guarda el movimiento, después mueve los saldos que
/// toca y, si algo falla, deshace lo que alcanzó a pasar.
///
/// Lo que cambia un movimiento, o lo que se pagó con él, pasa siempre por aquí
/// y va en una sola fila. Si la persona decide otra cosa mientras se guarda la
/// primera, cruzados mirarían el mismo saldo o la misma factura y una se
/// perdería.
class LocalLedger implements Ledger {
  LocalLedger({
    required this.transactions,
    required this.accounts,
    required this.now,
    this.seen,
    this.seenAccounts,
    InLine? line,
  }) : _line = line ?? InLine();

  final LocalTransactions transactions;
  final LocalAccounts accounts;
  final DateTime Function() now;
  final Seen<Transaction>? seen;
  final Seen<Account>? seenAccounts;
  final InLine _line;

  static int _seq = 0;

  /// Los envíos que ya se pidieron: el primero no puede estar guardado.
  final _asked = <String>{};

  /// Lo que se mandó a guardar y todavía no movió su saldo. Si se pierde la
  /// respuesta, el movimiento puede haber quedado sin él.
  final _unmoved = <String>{};

  /// Contra cuál de los saldos que ha dicho la persona se anotó cada movimiento
  /// en cada cuenta (ver [LocalAccounts.timesSaid]).
  final _said = <(String id, String accountId), int>{};

  /// Id único local.
  String newId(String prefix) =>
      '$prefix-${now().microsecondsSinceEpoch}-${_seq++}';

  /// Corre [steps] de un solo paso: hasta que terminen, nadie más cambia los
  /// movimientos ni lo que se pagó con ellos. El lugar en la fila se guarda
  /// desde ya.
  ///
  /// Adentro se usan los [LedgerSteps] que recibe. Llamar otra vez al libro
  /// sería esperar un turno que no va a llegar. [request] es para reconocer un
  /// doble toque (ver [InLine.run]).
  Future<T> inOneStep<T>(
    Future<T> Function(LedgerSteps now) steps, {
    Object? request,
  }) {
    // Con algo en camino, lo que se ve puede estar por cambiar.
    final upToDate = !_line.busy;
    return _line.run(
      () => steps(LedgerSteps._(this, upToDate: upToDate)),
      request: request,
    );
  }

  @override
  Future<Transaction> record({
    required TransactionKind kind,
    required int amount,
    required String accountId,
    required String categoryId,
    required Ownership ownership,
    String? title,
    String? note,
    DateTime? date,
    String? requestId,
  }) {
    assert(kind != TransactionKind.transfer, 'Los traslados usan move()');
    assert(amount > 0, 'El monto debe ser positivo');
    final tx = Transaction(
      id: requestId == null ? newId('m') : 'm-$requestId',
      title: (title?.trim().isNotEmpty ?? false)
          ? title!.trim()
          : Categories.byId(categoryId).name,
      amount: amount,
      kind: kind,
      accountId: accountId,
      categoryId: categoryId,
      ownership: ownership,
      date: date ?? now(),
      note: (note?.trim().isEmpty ?? true) ? null : note!.trim(),
      source: TransactionSource.manual,
    );
    return inOneStep((now) => now.record(tx));
  }

  /// Anota [tx] (ver [LedgerSteps.post]).
  Future<void> post(Transaction tx) => inOneStep((now) => now.post(tx));

  @override
  Future<void> change(Transaction before, Transaction after) =>
      inOneStep((now) => now.change(before, after));

  @override
  Future<void> editAll(
    Iterable<String> ids,
    Transaction Function(Transaction t) change,
  ) => inOneStep((now) => now.editAll(ids.toSet(), change));

  @override
  Future<void> remove(Transaction tx) => inOneStep((now) => now.remove(tx.id));

  @override
  Future<void> removeAll(Iterable<String> ids) =>
      inOneStep((now) => now.removeAll(ids.toSet()));

  @override
  Future<void> restore(Transaction tx) => inOneStep((now) => now.restore(tx));
}

/// Lo que se le puede hacer a los movimientos mientras se tiene el turno. Solo
/// lo usan las versiones locales de las operaciones.
///
/// Se parte siempre de lo que hay guardado y no de lo que se veía: así repetir
/// algo no lo hace dos veces, y un cambio no borra otro.
class LedgerSteps {
  LedgerSteps._(this._ledger, {required this.upToDate});

  final LocalLedger _ledger;

  /// Nadie cambió nada justo antes: lo que la app tiene a la vista es lo que
  /// hay, y no hace falta volver a pedirlo.
  final bool upToDate;

  /// Lo que se escribió en este paso. `null`, si se borró.
  final _written = <String, Transaction?>{};

  LocalTransactions get _repo => _ledger.transactions;
  Set<String> get _unmoved => _ledger._unmoved;

  /// Los movimientos como están ahora.
  Future<List<Transaction>> all() async {
    final known =
        (upToDate ? _ledger.seen?.call() : null) ??
        await currentOf<List<Transaction>>(_repo.watch());
    if (_written.isEmpty) return known;
    return [
      for (final t in known)
        if (!_written.containsKey(t.id)) t,
      ..._written.values.nonNulls,
    ];
  }

  /// Cómo está [id] ahora, o `null` si no está.
  Future<Transaction?> find(String id) async => _written.containsKey(id)
      ? _written[id]
      : (await all()).where((t) => t.id == id).firstOrNull;

  /// Guarda [tx] y devuelve lo que quedó: si ya se había enviado, lo de antes.
  Future<Transaction> record(Transaction tx) async {
    final done = _ledger._asked.add(tx.id) ? null : await find(tx.id);
    if (done == null) {
      await _addNew(tx);
      return tx;
    }
    // Quedó anotado y le faltaba su saldo.
    if (_unmoved.contains(tx.id)) await _turnInto(done, done);
    return done;
  }

  /// Anota [tx] y mueve los saldos que le tocan. Si algo falla no queda nada:
  /// volver a intentarlo no lo repite.
  ///
  /// Si ya estaba anotado, queda como dice [tx]: repetir "Ya lo pagué" sin ver
  /// que ya había quedado, o con otra cuenta, lo descuenta una sola vez.
  Future<void> post(Transaction tx) async {
    final saved = await find(tx.id);
    await (saved == null ? _addNew(tx) : _turnInto(saved, tx));
  }

  /// Borra [id] y devuelve sus saldos. Devuelve cómo estaba, o `null` si ya no
  /// estaba.
  Future<Transaction?> remove(String id) async {
    final gone = await find(id);
    if (gone == null) return null;
    await askOnce(
      () => _repo.delete(id),
      done: () async => await _fresh(id) == null,
    );
    _written[id] = null;
    try {
      // Un saldo que nunca se movió no se devuelve.
      if (!_unmoved.remove(id)) {
        await _move(revert: _effects(gone, await _heldFor([gone])));
      }
    } on Object {
      await _repo.add(gone);
      _written[id] = gone;
      rethrow;
    }
    return gone;
  }

  /// Borra muchos de una sola vez (lo que trajo un extracto). Quedan borrados
  /// todos o ninguno.
  ///
  /// Se borran como están ahora: si uno se marcó después como traslado a una
  /// cuenta que se lleva a mano, el saldo de esa cuenta también vuelve.
  Future<void> removeAll(Set<String> ids) async {
    final gone = [
      for (final t in await all())
        if (ids.contains(t.id)) t,
    ];
    if (gone.isEmpty) return;
    final wanted = {for (final t in gone) t.id};
    final held = await _heldFor(gone);
    await askOnce(
      () => _repo.deleteAll(wanted),
      done: () async =>
          !(await currentOf(_repo.watch())).any((t) => wanted.contains(t.id)),
    );
    _written.addAll({for (final id in wanted) id: null});
    try {
      await _move(revert: [for (final t in gone) ..._effects(t, held)]);
    } on Object {
      await _repo.addAll(gone);
      _written.addAll({for (final t in gone) t.id: t});
      rethrow;
    }
  }

  /// Vuelve a poner [tx], que se había borrado. Si ya volvió, no hace nada.
  Future<void> restore(Transaction tx) async {
    if (await find(tx.id) == null) await _add(tx);
  }

  /// Aplica lo que cambió de [before] a [after], y nada más: si entre tanto le
  /// cambió otra cosa (una nota, de quién es), esa se queda.
  ///
  /// Falla si ya no aplica: ponerle categoría a lo que se volvió un traslado.
  Future<void> change(Transaction before, Transaction after) {
    assert(before.id == after.id, 'Tiene que ser el mismo movimiento');
    return edit(before.id, (t) {
      final next = merged(t, before, after);
      if (!_same(merged(next, before, after), next) ||
          !_took(next, before, after)) {
        throw StateError('Ese cambio ya no aplica');
      }
      return next;
    });
  }

  /// Si [next] trae todo lo que cambió de [before] a [after].
  static bool _took(Transaction next, Transaction before, Transaction after) {
    bool took(Object? Function(Transaction t) of) =>
        of(before) == of(after) || of(next) == of(after);
    return took((t) => t.kind) &&
        took((t) => t.categoryId) &&
        took((t) => t.counterpartId);
  }

  /// Cambia [id] con [change], que recibe cómo está. Falla si ya no está.
  Future<void> edit(
    String id,
    Transaction Function(Transaction t) change,
  ) async {
    final saved = await find(id);
    if (saved == null) throw StateError('Ese movimiento ya no está');
    await _turnInto(saved, change(saved));
  }

  /// Cambia los de [ids] en un solo envío, sin contar los que quedan igual. Es
  /// para lo que no mueve saldos: la categoría, o si son personales o del
  /// negocio.
  Future<void> editAll(
    Set<String> ids,
    Transaction Function(Transaction t) change,
  ) async {
    if (ids.isEmpty) return;
    final changed = [
      for (final t in await all())
        if (ids.contains(t.id))
          if (change(t) case final after when !_same(t, after)) after,
    ];
    if (changed.isEmpty) return;
    await askOnce(
      () => _repo.updateAll(changed),
      done: () async {
        final now = {for (final t in await currentOf(_repo.watch())) t.id: t};
        return changed.every((t) => _same(now[t.id], t));
      },
    );
    _written.addAll({for (final t in changed) t.id: t});
  }

  /// [saved] con lo que cambió de [before] a [after].
  static Transaction merged(
    Transaction saved,
    Transaction before,
    Transaction after,
  ) {
    T pick<T>(T Function(Transaction t) of) =>
        of(before) == of(after) ? of(saved) : of(after);
    final kind = pick((t) => t.kind);
    final transfer = kind == TransactionKind.transfer;
    final category = pick((t) => t.categoryId);
    final internal = Categories.internal.id;
    return saved.copyWith(
      title: pick((t) => t.title),
      amount: pick((t) => t.amount),
      accountId: pick((t) => t.accountId),
      date: pick((t) => t.date),
      kind: kind,
      // Un traslado y su categoría van juntos, aunque lleguen de dos cambios.
      categoryId: transfer
          ? internal
          : category == internal
          ? Categories.other.id
          : category,
      ownership: pick((t) => t.ownership),
      needsReview: pick((t) => t.needsReview),
      note: pick((t) => t.note) ?? '',
      incoming: transfer && pick((t) => t.incoming),
      counterpartId: () => transfer ? pick((t) => t.counterpartId) : null,
    );
  }

  /// Uno que ya se había borrado (otro "Ya lo pagué" del mismo mes) se anota
  /// contra el saldo de hoy. Al devolver uno, en cambio, vuelve como estaba.
  Future<void> _addNew(Transaction tx) {
    _ledger._said.removeWhere((key, _) => key.$1 == tx.id);
    return _add(tx);
  }

  Future<void> _add(Transaction tx) async {
    _unmoved.add(tx.id);
    await askOnce(
      () => _repo.add(tx),
      done: () async => await _fresh(tx.id) != null,
    );
    _written[tx.id] = tx;
    try {
      await _move(apply: _effects(tx, await _heldFor([tx])));
      _unmoved.remove(tx.id);
    } on Object {
      await _repo.delete(tx.id);
      _written[tx.id] = null;
      rethrow;
    }
  }

  /// Escribe [after] en el lugar de [saved] y lleva los saldos de uno al otro.
  Future<void> _turnInto(Transaction saved, Transaction after) async {
    final moved = !_unmoved.contains(after.id);
    if (moved && _same(saved, after)) return;
    final held = await _heldFor([saved, after]);
    final was = moved ? _effects(saved, held) : const <_Effect>[];
    final now = _effects(after, held);
    if (!_same(saved, after)) await _update(after);
    if (!listEquals(was, now)) {
      try {
        await _move(revert: was, apply: now);
      } on Object {
        await _update(saved);
        rethrow;
      }
    }
    _unmoved.remove(after.id);
  }

  Future<void> _update(Transaction t) async {
    await askOnce(
      () => _repo.update(t),
      done: () async => _same(await _fresh(t.id), t),
    );
    _written[t.id] = t;
  }

  /// Cómo está [id] en el repositorio, sin fiarse de lo que ya se sabe.
  Future<Transaction?> _fresh(String id) async =>
      (await currentOf(_repo.watch())).where((t) => t.id == id).firstOrNull;

  static bool _same(Transaction? a, Transaction b) {
    Object of(Transaction t) => (
      (t.title, t.amount, t.kind, t.accountId, t.categoryId, t.ownership),
      (t.date, t.needsReview, t.note, t.incoming, t.counterpartId),
    );
    return a != null && of(a) == of(b);
  }

  /// El traslado [t] también cambia el saldo de la otra cuenta, si la persona
  /// la lleva a mano. Los que se hicieron desde Inti ya lo movieron.
  static bool _reachesOther(Transaction t) =>
      t.isTransfer &&
      t.counterpartId != null &&
      t.source != TransactionSource.inti;

  /// Las cuentas que la persona lleva a mano. Solo se piden si alguno de [list]
  /// las necesita y no están ya a la vista.
  Future<Set<String>> _heldFor(List<Transaction> list) async {
    final others = {
      for (final t in list)
        if (_reachesOther(t)) t.counterpartId!,
    };
    if (others.isEmpty) return const {};
    final known = _ledger.seenAccounts?.call() ?? const <Account>[];
    final all = others.every((id) => known.any((a) => a.id == id))
        ? known
        : await currentOf(_ledger.accounts.watch());
    return {
      for (final a in all)
        if (a.isManual) a.id,
    };
  }

  /// Si [t] mueve el saldo de su cuenta. El de una conectada lo trae su banco,
  /// un extracto cuenta lo que ya pasó, y lo que se hizo desde Inti lo movió
  /// quien dio la orden.
  static bool _movesOwn(Transaction t) => switch (t.source) {
    TransactionSource.manual || TransactionSource.notice => true,
    TransactionSource.synced ||
    TransactionSource.imported ||
    TransactionSource.inti => false,
  };

  /// Los saldos que [t] movió en Inti, con [held] las cuentas llevadas a mano.
  ///
  /// En un traslado también cambia el de la otra cuenta si la persona la lleva
  /// a mano: un retiro del cajero le suma al efectivo.
  static List<_Effect> _effects(Transaction t, Set<String> held) => [
    if (_movesOwn(t)) (id: t.id, accountId: t.accountId, delta: t.signedAmount),
    if (_reachesOther(t) && held.contains(t.counterpartId))
      (id: t.id, accountId: t.counterpartId!, delta: -t.signedAmount),
  ];

  /// Quita unos efectos y pone otros. Si uno falla, devuelve los que ya hizo.
  ///
  /// Los de antes de que la persona dijera el saldo de hoy ya venían incluidos
  /// en él: ni se quitan ni se ponen.
  Future<void> _move({
    List<_Effect> revert = const [],
    List<_Effect> apply = const [],
  }) async {
    final accounts = _ledger.accounts;
    int said(_Effect e) => accounts.timesSaid(e.accountId);
    bool counts(_Effect e, {required int unless}) =>
        (_ledger._said[(e.id, e.accountId)] ??= unless) == said(e);
    Future<void> on(_Effect e) => accounts.applyDelta(e.accountId, e.delta);
    Future<void> off(_Effect e) => accounts.revertDelta(e.accountId, e.delta);
    final undo = <Future<void> Function()>[];
    try {
      // El que no pasó por aquí estaba desde antes de que dijera alguno.
      for (final e in revert.where((e) => counts(e, unless: 0))) {
        await off(e);
        undo.add(() => on(e));
      }
      for (final e in apply.where((e) => counts(e, unless: said(e)))) {
        await on(e);
        undo.add(() => off(e));
      }
    } on Object {
      for (final step in undo.reversed) {
        await step();
      }
      rethrow;
    }
  }
}

/// La fila de todo lo que mueve plata: los movimientos, y las facturas, los
/// proveedores y las cotizaciones que se pagan o se registran con ellos.
final moneyLineProvider = Provider<InLine>((ref) => InLine());

final ledgerProvider = Provider<Ledger>(
  (ref) => ref.watch(localLedgerProvider),
);

/// El libro sin servidor, para las versiones locales que hacen varias cosas en
/// un solo turno.
final localLedgerProvider = Provider<LocalLedger>(
  (ref) => LocalLedger(
    transactions:
        ref.watch(transactionsRepositoryProvider) as LocalTransactions,
    accounts: ref.watch(accountsRepositoryProvider) as LocalAccounts,
    now: ref.watch(clockProvider),
    line: ref.watch(moneyLineProvider),
    seen: () => ref.read(transactionsProvider).upToDate,
    seenAccounts: () => ref.read(accountsProvider).upToDate,
  ),
);
