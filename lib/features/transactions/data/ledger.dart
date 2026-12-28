import 'dart:async' show FutureOr;

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Lo que un movimiento le hace al saldo de una cuenta.
@immutable
class _Effect {
  const _Effect(this.accountId, this.delta);

  final String accountId;
  final int delta;

  @override
  bool operator ==(Object other) =>
      other is _Effect && other.accountId == accountId && other.delta == delta;

  @override
  int get hashCode => Object.hash(accountId, delta);
}

/// Registra movimientos manuales y mantiene los saldos coherentes: cada
/// gasto, ingreso, traslado o borrado se refleja en las cuentas que toca.
///
/// Cada cambio queda completo o no queda, y pedir dos veces lo mismo (un doble
/// toque en "Deshacer") no mueve la plata dos veces.
///
/// Lo que se le hace a un movimiento pasa siempre por aquí, y va en fila: si la
/// persona se corrige mientras se guarda lo anterior, los dos cambios mirarían
/// el mismo saldo y uno se perdería.
class Ledger {
  Ledger({
    required this.transactions,
    required this.accounts,
    required this.now,
  });

  final TransactionsRepository transactions;
  final AccountsRepository accounts;
  final DateTime Function() now;

  static int _seq = 0;

  /// Lo que se borró y no ha vuelto.
  final _removed = <String>{};

  /// Lo que ya se pidió anotar.
  final _asked = <String>{};

  /// Lo que va en camino, por movimiento.
  final _line = InLine();

  /// Lo que se mandó a guardar y todavía no movió su saldo. Si se pierde la
  /// respuesta, el movimiento puede haber quedado sin él.
  final _unmoved = <String>{};

  /// Id único local (el backend asignará el definitivo).
  String newId(String prefix) =>
      '$prefix-${now().microsecondsSinceEpoch}-${_seq++}';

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
  }) {
    assert(kind != TransactionKind.transfer, 'Los traslados usan move()');
    assert(amount > 0, 'El monto debe ser positivo');
    final id = requestId == null ? newId('m') : 'm-$requestId';
    return _line.run([id], () async {
      if (!_asked.add(id)) {
        final done = await _saved(id);
        if (done != null) {
          if (_unmoved.contains(id)) {
            await _move(apply: _effects(done, await _heldFor([done])));
            _unmoved.remove(id);
          }
          return done;
        }
      }
      final tx = Transaction(
        id: id,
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
      await _post(tx);
      return tx;
    });
  }

  /// Anota [tx] y mueve los saldos que le tocan. Si algo falla no queda nada:
  /// volver a intentarlo no lo repite.
  ///
  /// Si ya estaba anotado, queda como dice [tx]: repetir "Ya lo pagué" sin ver
  /// que ya había quedado, o con otra cuenta, lo descuenta una sola vez.
  Future<void> post(Transaction tx) => _line.run([tx.id], () async {
    final saved = _asked.add(tx.id) ? null : await _saved(tx.id);
    await (saved == null ? _post(tx) : _turnInto(saved, tx));
  });

  Future<void> _post(Transaction tx) async {
    _removed.remove(tx.id);
    _unmoved.add(tx.id);
    try {
      await transactions.add(tx);
    } on Object {
      // ¿Quedó y se perdió la respuesta? Entonces solo falta el saldo.
      if (await _saved(tx.id) == null) rethrow;
    }
    try {
      await _move(apply: _effects(tx, await _heldFor([tx])));
      _unmoved.remove(tx.id);
    } on Object {
      await transactions.delete(tx.id);
      rethrow;
    }
  }

  /// Borra un movimiento y deja los saldos como si nunca se hubiera anotado.
  /// Uno importado de un extracto nunca los movió: solo se borra.
  Future<void> remove(Transaction tx) {
    final sure = !_line.busy(tx.id);
    return _line.run([tx.id], () async {
      if (!_removed.add(tx.id)) return;
      try {
        // Con algo en camino, lo que se ve pudo no quedar: se borra como está.
        final gone = sure ? tx : await _saved(tx.id) ?? tx;
        try {
          await transactions.delete(gone.id);
        } on Object {
          // ¿Se borró y se perdió la respuesta? Entonces solo falta el saldo.
          if (await _saved(gone.id) != null) rethrow;
        }
        try {
          // Un saldo que nunca se movió no se devuelve.
          if (!_unmoved.remove(gone.id)) {
            await _move(revert: _effects(gone, await _heldFor([gone])));
          }
        } on Object {
          await transactions.add(gone);
          rethrow;
        }
      } on Object {
        _removed.remove(tx.id);
        rethrow;
      }
    });
  }

  /// Borra muchos de una sola vez (lo que trajo un extracto). Quedan borrados
  /// todos o ninguno.
  ///
  /// Se borran como están ahora: si uno se marcó después como traslado a una
  /// cuenta que se lleva a mano, el saldo de esa cuenta también vuelve.
  Future<void> removeAll(Iterable<String> ids) {
    final asked = ids.toSet();
    return _line.run(asked, () async {
      final wanted = asked.difference(_removed);
      if (wanted.isEmpty) return;
      final gone = [
        for (final t in await currentOf(transactions.watch()))
          if (wanted.contains(t.id)) t,
      ];
      final held = await _heldFor(gone);
      _removed.addAll(wanted);
      try {
        await transactions.deleteAll(wanted);
        try {
          await _move(revert: [for (final t in gone) ..._effects(t, held)]);
        } on Object {
          await transactions.addAll(gone);
          rethrow;
        }
      } on Object {
        _removed.removeAll(wanted);
        rethrow;
      }
    });
  }

  /// Deshace [remove]: el mismo movimiento vuelve, con su efecto en el saldo.
  Future<void> restore(Transaction tx) => _line.run([tx.id], () async {
    if (!_removed.contains(tx.id)) return;
    try {
      await _post(tx);
    } on Object {
      _removed.add(tx.id);
      rethrow;
    }
  });

  /// Cambia [before] por [after] (la categoría, si fue un traslado, a dónde
  /// llegó) y lleva los saldos de uno al otro. Con los dos al revés, lo
  /// deshace.
  ///
  /// Si para saber cómo queda hay que esperar algo, [after] puede llegar
  /// después: su lugar en la fila se guarda desde ya.
  Future<void> change(Transaction before, FutureOr<Transaction> after) {
    // Con algo en camino, lo que se ve ([before]) pudo no quedar.
    final sure = !_line.busy(before.id);
    return _line.run([before.id], () async {
      final next = await after;
      assert(before.id == next.id, 'Tiene que ser el mismo movimiento');
      final held = await _heldFor([before, next]);
      // Si el saldo no cambia, basta con escribirlo.
      if (sure &&
          !_unmoved.contains(next.id) &&
          listEquals(_effects(before, held), _effects(next, held))) {
        return await transactions.update(next);
      }
      final saved = await _saved(next.id);
      await (saved == null
          ? transactions.update(next)
          : _turnInto(saved, next, held: held));
    });
  }

  /// Escribe [after] en el lugar de [saved] y lleva los saldos de uno al otro.
  /// Parte de lo que hay guardado, no de lo que se veía: si ya se había hecho,
  /// el saldo no se mueve otra vez.
  Future<void> _turnInto(
    Transaction saved,
    Transaction after, {
    Set<String> held = const {},
  }) async {
    final own = held.isEmpty ? await _heldFor([saved, after]) : held;
    final was = _unmoved.contains(after.id)
        ? const <_Effect>[]
        : _effects(saved, own);
    final now = _effects(after, own);
    try {
      await transactions.update(after);
    } on Object {
      // ¿Quedó y se perdió la respuesta? Entonces solo falta el saldo.
      final current = await _saved(after.id);
      if (listEquals(was, now) ||
          current == null ||
          !listEquals(_effects(current, own), now)) {
        rethrow;
      }
    }
    if (!listEquals(was, now)) {
      try {
        await _move(revert: was, apply: now);
      } on Object {
        await transactions.update(saved);
        rethrow;
      }
    }
    _unmoved.remove(after.id);
  }

  /// Cómo está guardado, o `null` si no está.
  Future<Transaction?> _saved(String id) async =>
      (await currentOf(transactions.watch()))
          .where((t) => t.id == id)
          .firstOrNull;

  /// El traslado [t] también cambia el saldo de la otra cuenta, si la persona
  /// la lleva a mano. Los que se hicieron desde Inti ya lo movieron.
  static bool _reachesOther(Transaction t) =>
      t.isTransfer &&
      t.counterpartId != null &&
      t.source != TransactionSource.inti;

  /// Las cuentas que la persona lleva a mano. Solo se piden si alguno de [list]
  /// las necesita.
  Future<Set<String>> _heldFor(List<Transaction> list) async =>
      !list.any(_reachesOther)
      ? const {}
      : {
          for (final a in await currentOf(accounts.watch()))
            if (a.isManual) a.id,
        };

  /// Los saldos que [t] movió en Inti, con [held] las cuentas llevadas a mano.
  ///
  /// El de una cuenta conectada lo trae su banco. Aquí solo cambian el de un
  /// movimiento anotado a mano y, en un traslado, el de la otra cuenta si la
  /// persona la lleva a mano: un retiro del cajero le suma al efectivo.
  static List<_Effect> _effects(Transaction t, Set<String> held) => [
    if (t.source == TransactionSource.manual)
      _Effect(t.accountId, t.signedAmount),
    if (_reachesOther(t) && held.contains(t.counterpartId))
      _Effect(t.counterpartId!, -t.signedAmount),
  ];

  /// Quita unos efectos y pone otros. Si uno falla, devuelve los que ya hizo.
  Future<void> _move({
    List<_Effect> revert = const [],
    List<_Effect> apply = const [],
  }) async {
    Future<void> on(_Effect e) => accounts.applyDelta(e.accountId, e.delta);
    Future<void> off(_Effect e) => accounts.revertDelta(e.accountId, e.delta);
    final undo = <Future<void> Function()>[];
    try {
      for (final e in revert) {
        await off(e);
        undo.add(() => on(e));
      }
      for (final e in apply) {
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

final ledgerProvider = Provider<Ledger>(
  (ref) => Ledger(
    transactions: ref.watch(transactionsRepositoryProvider),
    accounts: ref.watch(accountsRepositoryProvider),
    now: ref.watch(clockProvider),
  ),
);
