import 'dart:async';

import 'package:inti/features/bank_notices/data/bank_notice_reader.dart';

/// Un teléfono de mentira, para probar las pantallas sin uno de verdad.
///
/// Empieza como uno recién comprado: deja leer avisos, pero nadie le ha dado el
/// permiso a Inti. Las pruebas cambian [now] como cambiaría en el teléfono.
class MockBankNoticeReader implements BankNoticeReader {
  MockBankNoticeReader({
    this.now = const BankReaderState(support: ReaderSupport.yes),
    this.opensPermission = true,
  });

  /// Cómo está el lector ahora mismo.
  BankReaderState now;

  /// Si el teléfono tiene la página del permiso.
  bool opensPermission;

  /// Cuántas veces se le pidió el permiso a la persona.
  int permissionRequests = 0;

  /// Los catálogos que le mandó la app.
  final catalogs = <String>[];

  final _delivered = StreamController<int>.broadcast();

  /// La persona da o quita el permiso en los ajustes del teléfono.
  void allow({bool access = true}) => now = _with(
    status: access ? ReaderStatus.ok : ReaderStatus.noAccess,
    owner: now.owner,
  );

  /// El servidor recibió [count] avisos.
  void deliver(int count) => _delivered.add(count);

  BankReaderState _with({required ReaderStatus status, String? owner}) =>
      BankReaderState(
        support: now.support,
        status: status,
        owner: owner,
        pending: now.pending,
        gaps: now.gaps,
        covered: now.covered,
        checkedAt: now.checkedAt,
        noticeAt: now.noticeAt,
        catalogVersion: now.catalogVersion,
      );

  @override
  Future<BankReaderState> state() async => now;

  @override
  Future<BankReaderState> test() async => now;

  @override
  Future<bool> openPermission() async {
    permissionRequests++;
    return opensPermission;
  }

  @override
  Future<void> link({
    required String server,
    required String device,
    required String secret,
    required String owner,
  }) async => now = _with(status: now.status, owner: owner);

  @override
  Future<int> stop({bool erase = false}) async {
    now = erase
        ? BankReaderState(support: now.support, status: now.status)
        : _with(status: now.status);
    return now.pending;
  }

  @override
  Future<int> useCatalog(String json) async {
    catalogs.add(json);
    return now.catalogVersion;
  }

  @override
  Future<bool> paste(String text) async => text.trim().isNotEmpty;

  @override
  Stream<int> get delivered => _delivered.stream;
}
