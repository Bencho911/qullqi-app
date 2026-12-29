import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/transactions/data/api_transactions_repository.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

void main() {
  late FakeServer server;
  late FakePerson ana;
  late String nequi;

  setUp(() {
    server = FakeServer();
    ana = server.person();
    nequi = ana.account();
  });

  test('uno que trajo un aviso del banco', () {
    final cash = ana.account(name: 'Efectivo', kind: 'cash');
    final id = ana.movement(
      nequi,
      60000,
      kind: 'transfer',
      counterpartId: cash,
      needsReview: true,
      // Las 11:30 de la noche en Colombia: en UTC ya es otro día.
      at: DateTime.utc(2026, 11, 1, 4, 30),
    );
    final t = transactionFromServer(ana.find('transactions', id)!);
    expect(t.id, id);
    expect(t.amount, 60000);
    expect(t.isTransfer, isTrue);
    expect(t.counterpartId, cash);
    expect(t.effectOn(cash), 60000);
    expect(t.category, Categories.internal);
    expect(t.needsReview, isTrue);
    expect(t.date, DateTime(2026, 10, 31, 23, 30));
    expect(t.source, TransactionSource.synced);
    expect(t.canDelete, isFalse);
  });

  test('de dónde vino decide si se puede borrar', () {
    Transaction from(String source) => transactionFromServer({
      ...ana.find('transactions', ana.movement(nequi, 1000))!,
      'source': source,
    });
    expect(from('manual').source, TransactionSource.manual);
    expect(from('imported').source, TransactionSource.imported);
    expect(from('algo_nuevo').canDelete, isFalse);
  });

  test('una categoría nueva se ve como «Otros»', () {
    final t = transactionFromServer({
      ...ana.find('transactions', ana.movement(nequi, 1000))!,
      'categoryId': 'mascotas',
      'ownership': 'familia',
      'original': {'currency': 'USD', 'amount': 17.18},
    });
    expect(t.category, Categories.other);
  });

  testWidgets('van del más reciente al más antiguo, y uno raro no tumba a los '
      'demás', (t) async {
    final noon = DateTime.utc(2026, 10, 20, 17);
    ana
      ..movement(nequi, 1000, title: 'Viejo', at: DateTime.utc(2026, 9))
      ..movement(nequi, 1000, title: 'Primero', at: noon)
      ..movement(nequi, 1000, title: 'Segundo', at: noon)
      ..movement(nequi, 1000, title: 'Nuevo', at: DateTime.utc(2026, 10, 24))
      // Un tipo que esta versión no sabe contar: ni gasto ni ingreso.
      ..put('transactions', {
        ...ana.list('transactions').last,
        'id': 'raro',
        'kind': 'devolucion',
      });
    final phone = FakePhone(server);
    await phone.signIn(ana);
    final app = await phone.run();
    app
      ..read(sessionProvider)
      ..listen(transactionsProvider, (_, _) {});
    await t.pump(const Duration(seconds: 1));
    expect(app.read(transactionsProvider).requireValue.map((x) => x.title), [
      'Nuevo',
      'Segundo',
      'Primero',
      'Viejo',
    ]);
    await phone.stop();
  });

  testWidgets('los de un mismo día de un extracto conservan su orden', (
    t,
  ) async {
    for (var i = 0; i < 300; i++) {
      ana.movement(
        nequi,
        1000,
        title: '$i',
        source: 'imported',
        dayOnly: true,
        at: DateTime.utc(2026, 10, 20 - i ~/ 100, 5),
      );
    }
    final phone = FakePhone(server);
    await phone.signIn(ana);
    final app = await phone.run();
    app
      ..read(sessionProvider)
      ..listen(transactionsProvider, (_, _) {});
    await t.pump(const Duration(seconds: 1));
    expect(app.read(transactionsProvider).requireValue.map((x) => x.title), [
      for (final first in [0, 100, 200])
        for (var i = 99; i >= 0; i--) '${first + i}',
    ]);
    await phone.stop();
  });
}
