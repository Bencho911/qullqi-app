import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/domain/statement_cells.dart';
import 'package:inti/features/statements/domain/statement_table.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Abre el selector de archivos del teléfono.
abstract interface class StatementPicker {
  /// `null` si la persona cerró el selector sin elegir. Lanza
  /// [StatementException] si el archivo es tan grande que ni se puede abrir.
  Future<StatementFile?> pick();
}

final statementPickerProvider = Provider<StatementPicker>(
  (ref) => const DeviceStatementPicker(),
);

class DeviceStatementPicker implements StatementPicker {
  const DeviceStatementPicker();

  @override
  Future<StatementFile?> pick() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Elige tu extracto',
      type: FileType.custom,
      allowedExtensions: StatementFormat.extensions,
    );
    if (file == null) return null;
    // Antes de traerlo a la memoria: un video de 3 GB tumbaría la app.
    if ((await file.length() ?? 0) > maxStatementBytes) {
      throw const StatementException(StatementProblem.tooLarge);
    }
    return StatementFile(name: file.name, bytes: await file.readAsBytes());
  }
}

/// Convierte un extracto en renglones.
abstract interface class StatementReader {
  /// [password] es la clave de un PDF protegido: se usa para abrirlo y no se
  /// guarda. Sin ella, uno protegido lanza [StatementProblem.protected]; si no
  /// es, [StatementProblem.wrongPassword].
  Future<StatementReading> read(StatementFile file, {String? password});
}

final statementReaderProvider = Provider<StatementReader>((ref) {
  final now = ref.watch(clockProvider);
  return DefaultStatementReader(
    now: now,
    server: MockServerStatementReader(
      now: now,
      latency: ref.watch(mockLatencyProvider),
    ),
  );
});

/// Desde este tamaño, leerlo aquí mismo dejaría la pantalla quieta.
const int _heavy = 256 * 1024;

StatementReading _readCsv((Uint8List, DateTime) file) =>
    readStatementText(decodeStatementText(file.$1), now: file.$2);

/// El CSV se lee en el teléfono. El PDF y el Excel van al servidor, que
/// tiene los lectores de cada banco.
class DefaultStatementReader implements StatementReader {
  const DefaultStatementReader({required this.now, required this.server});

  final DateTime Function() now;
  final StatementReader server;

  @override
  Future<StatementReading> read(StatementFile file, {String? password}) async {
    final format = file.format;
    if (format == null) {
      throw const StatementException(StatementProblem.unsupported);
    }
    if (file.bytes.length > maxStatementBytes) {
      throw const StatementException(StatementProblem.tooLarge);
    }
    if (file.bytes.isEmpty) {
      throw const StatementException(StatementProblem.noMovements);
    }
    if (format != StatementFormat.csv) {
      return await server.read(file, password: password);
    }
    final job = (file.bytes, now());
    return file.bytes.length < _heavy
        ? _readCsv(job)
        : await compute(_readCsv, job);
  }
}

/// Lector del servidor simulado: devuelve movimientos de ejemplo del mes
/// pasado. Un PDF cifrado pide su clave como lo haría el servidor; para probar,
/// cualquiera de cuatro caracteres o más lo abre.
class MockServerStatementReader implements StatementReader {
  MockServerStatementReader({required this.now, required this.latency});

  final DateTime Function() now;
  final Duration latency;

  @override
  Future<StatementReading> read(StatementFile file, {String? password}) async {
    await Future<void>.delayed(latency * 3);
    // Los PDF cifrados declaran /Encrypt en su diccionario.
    if (file.format == StatementFormat.pdf &&
        String.fromCharCodes(file.bytes).contains('/Encrypt') &&
        (password?.length ?? 0) < 4) {
      throw StatementException(
        password == null
            ? StatementProblem.protected
            : StatementProblem.wrongPassword,
      );
    }
    final today = dateOnly(now());
    DateTime ago(int d) => today.subtract(Duration(days: d));
    return StatementReading([
      StatementLine(date: ago(34), description: 'Arriendo', amount: -1200000),
      StatementLine(
        date: ago(36),
        description: 'Compra en Carulla Pepe Sierra',
        amount: -186300,
      ),
      StatementLine(date: ago(38), description: 'Uber', amount: -23400),
      StatementLine(date: ago(40), description: 'Netflix.com', amount: -38900),
      StatementLine(
        date: ago(41),
        description: 'Transferencia de Laura Gómez',
        amount: 150000,
      ),
      StatementLine(
        date: ago(45),
        description: 'Droguería Cruz Verde',
        amount: -42700,
      ),
    ]);
  }
}

/// Guarda los renglones elegidos como movimientos de la cuenta.
///
/// No cambia el saldo: el extracto cuenta el pasado, y el saldo de hoy ya
/// los incluye (lo trae el banco o lo escribió la persona).
class StatementImporter {
  StatementImporter({
    required this.transactions,
    required this.ledger,
    this.rules = const [],
  });

  final TransactionsRepository transactions;
  final Ledger ledger;

  /// Reglas de categoría de la persona: mandan sobre la categoría supuesta.
  final List<CategoryRule> rules;

  /// Los guarda todos de una vez y los devuelve, para poder quitarlos si algo
  /// quedó mal (`Ledger.removeAll`). [onProgress] dice cuántos van.
  ///
  /// [requestId] es el número del envío: reintentar con el mismo no los repite,
  /// aunque la primera vez sí hubieran quedado.
  Future<List<Transaction>> import(
    Account account,
    List<StatementLine> lines, {
    String? requestId,
    void Function(int done)? onProgress,
  }) async {
    final batch = requestId ?? ledger.newId('');
    final book = RuleBook(rules);
    final added = [
      for (final (i, l) in lines.indexed)
        _toTransaction('x-$batch-$i', account, l, book),
    ];
    await transactions.addAll(added, onProgress: onProgress);
    return added;
  }

  Transaction _toTransaction(
    String id,
    Account account,
    StatementLine l,
    RuleBook book,
  ) => Transaction(
    id: id,
    title: l.description,
    amount: l.amount.abs(),
    kind: l.amount > 0 ? TransactionKind.income : TransactionKind.expense,
    accountId: account.id,
    categoryId: book.ruleFor(l.description)?.categoryId ?? guessCategory(l),
    ownership: account.ownership,
    date: l.date,
    needsReview: looksLikeTransfer(l, card: account.isCard),
    source: TransactionSource.imported,
  );
}

final statementImporterProvider = Provider<StatementImporter>(
  (ref) => StatementImporter(
    transactions: ref.watch(transactionsRepositoryProvider),
    ledger: ref.watch(ledgerProvider),
    rules: ref.watch(categoryRulesProvider),
  ),
);
