import 'package:flutter/foundation.dart' show mergeSort;

import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Los movimientos en el servidor.
class ApiTransactionsRepository implements TransactionsRepository {
  const ApiTransactionsRepository(this._copy);

  final ServerCopy _copy;

  @override
  Stream<List<Transaction>> watch() => _copy
      .watch(ServerList.transactions, transactionFromServer)
      .map(_latestFirst);

  /// Llegan en el orden en que se anotaron: entre los del mismo momento, como
  /// los de un extracto, queda primero el que se anotó después.
  static List<Transaction> _latestFirst(List<Transaction> all) {
    final latest = all.reversed.toList();
    mergeSort(latest, compare: (a, b) => b.date.compareTo(a.date));
    return latest;
  }

  /// Falta conectar lo que escribe: por ahora falla, para que nadie crea que
  /// quedó guardado.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(
    UnsupportedError('Todavía no se guarda en el servidor'),
  );
}

/// Un movimiento como llega del servidor.
Transaction transactionFromServer(Json j) => Transaction(
  id: j['id']! as String,
  title: j['title']! as String,
  amount: j.pesos('amount')!,
  kind: TransactionKind.values.byName(j['kind']! as String),
  accountId: j['accountId']! as String,
  counterpartId: j['counterpartId'] as String?,
  incoming: j['incoming'] == true,
  categoryId: j['categoryId'] as String? ?? Categories.other.id,
  ownership: j.pick(
    'ownership',
    Ownership.values.asNameMap(),
    orElse: Ownership.personal,
  ),
  date: j.instant('date')!,
  needsReview: j['needsReview'] == true,
  note: j['note'] as String?,
  source: j.pick('source', const {
    'manual': TransactionSource.manual,
    'imported': TransactionSource.imported,
    // Lo que trajo un aviso del banco, y lo que esta versión no conozca: no se
    // borra creyendo que lo anotó la persona.
  }, orElse: TransactionSource.synced),
);
