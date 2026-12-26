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

  /// Los envíos que ya se pidieron, y los que van en camino.
  final _asked = <String>{};
  final _sending = OneAtATime();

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
    return _sending.run(id, 'record', () async {
      if (!_asked.add(id)) {
        final done = (await currentOf(transactions.watch()))
            .where((t) => t.id == id)
            .firstOrNull;
        if (done != null) {
          if (_unmoved.contains(id)) {
            await _move(apply: await _effectsOf(done));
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
      await post(tx);
      return tx;
    });
  }

  /// Anota [tx] y mueve los saldos que le tocan. Si algo falla no queda nada:
  /// volver a intentarlo no lo repite.
  Future<void> post(Transaction tx) async {
    _removed.remove(tx.id);
    _unmoved.add(tx.id);
    try {
      await transactions.add(tx);
    } on Object {
      // ¿Quedó y se perdió la respuesta? Entonces solo falta el saldo.
      final all = await currentOf(transactions.watch());
      if (!all.any((t) => t.id == tx.id)) rethrow;
    }
    try {
      await _move(apply: await _effectsOf(tx));
      _unmoved.remove(tx.id);
    } on Object {
      await transactions.delete(tx.id);
      rethrow;
    }
  }

  /// Borra un movimiento y deja los saldos como si nunca se hubiera anotado.
  /// Uno importado de un extracto nunca los movió: solo se borra.
  Future<void> remove(Transaction tx) async {
    if (!_removed.add(tx.id)) return;
    try {
      await transactions.delete(tx.id);
      try {
        // Un saldo que nunca se movió no se devuelve.
        if (!_unmoved.remove(tx.id)) {
          await _move(revert: await _effectsOf(tx));
        }
      } on Object {
        await transactions.add(tx);
        rethrow;
      }
    } on Object {
      _removed.remove(tx.id);
      rethrow;
    }
  }

  /// Borra muchos de una sola vez (lo que trajo un extracto). Quedan borrados
  /// todos o ninguno.
  ///
  /// Se borran como están ahora: si uno se marcó después como traslado a una
  /// cuenta que se lleva a mano, el saldo de esa cuenta también vuelve.
  Future<void> removeAll(Iterable<String> ids) async {
    final wanted = {
      for (final id in ids)
        if (!_removed.contains(id)) id,
    };
    if (wanted.isEmpty) return;
    final gone = [
      for (final t in await currentOf(transactions.watch()))
        if (wanted.contains(t.id)) t,
    ];
    final effects = [for (final t in gone) ...await _effectsOf(t)];
    _removed.addAll(wanted);
    try {
      await transactions.deleteAll(wanted);
      try {
        await _move(revert: effects);
      } on Object {
        await transactions.addAll(gone);
        rethrow;
      }
    } on Object {
      _removed.removeAll(wanted);
      rethrow;
    }
  }

  /// Deshace [remove]: el mismo movimiento vuelve, con su efecto en el saldo.
  Future<void> restore(Transaction tx) async {
    if (!_removed.contains(tx.id)) return;
    try {
      await post(tx);
    } on Object {
      _removed.add(tx.id);
      rethrow;
    }
  }

  /// Cambia [before] por [after] (la categoría, si fue un traslado, a dónde
  /// llegó) y lleva los saldos de uno al otro. Con los dos al revés, lo
  /// deshace.
  Future<void> change(Transaction before, Transaction after) async {
    assert(before.id == after.id, 'Tiene que ser el mismo movimiento');
    final was = await _effectsOf(before);
    final now = await _effectsOf(after);
    if (listEquals(was, now)) {
      await transactions.update(after);
      return;
    }

    // Ya se había hecho: solo falta dejarlo escrito.
    final current = (await currentOf(transactions.watch()))
        .where((t) => t.id == before.id)
        .firstOrNull;
    await transactions.update(after);
    if (current == null || !listEquals(await _effectsOf(current), was)) return;
    try {
      await _move(revert: was, apply: now);
    } on Object {
      await transactions.update(before);
      rethrow;
    }
  }

  /// Los saldos que [tx] movió en Inti.
  ///
  /// El de una cuenta conectada lo trae su banco. Aquí solo cambian el de un
  /// movimiento anotado a mano y, en un traslado, el de la otra cuenta si la
  /// persona la lleva a mano: un retiro del cajero le suma al efectivo.
  Future<List<_Effect>> _effectsOf(Transaction tx) async {
    final other = tx.counterpartId;
    final movesOther =
        tx.isTransfer &&
        other != null &&
        tx.source != TransactionSource.inti &&
        (await currentOf(accounts.watch()))
            .any((a) => a.id == other && a.isManual);
    return [
      if (tx.source == TransactionSource.manual)
        _Effect(tx.accountId, tx.signedAmount),
      if (movesOther) _Effect(other, -tx.signedAmount),
    ];
  }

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
