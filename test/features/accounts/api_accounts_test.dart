import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/api/json.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/data/api_accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';

import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

void main() {
  late FakeServer server;
  late FakePerson ana;

  setUp(() {
    server = FakeServer();
    ana = server.person();
  });

  /// Una cuenta como la manda el servidor, con lo que se le quiera cambiar.
  Account read(Json changes) {
    final id = ana.account();
    return accountFromServer({...ana.find('accounts', id)!, ...changes});
  }

  group('Lo que llega del servidor', () {
    test('una billetera que llevan los avisos', () {
      final id = ana.account(keptBy: 'notices');
      final a = accountFromServer(ana.find('accounts', id)!);
      expect(a.shortName, 'Nequi');
      expect(a.initials, 'NQ');
      expect(a.kind, AccountKind.wallet);
      expect(a.balance, 850000);
      expect(a.status, ConnectionStatus.connected);
      expect(a.ownership, Ownership.personal);
      // Con el reloj de Colombia: en UTC eran las 19:45.
      expect(a.lastSync, DateTime(2026, 10, 24, 14, 45));
      expect(a.paymentsEnabled, isFalse);
    });

    test('una tarjeta, con lo que pidió y lo que falta', () {
      final id = ana.account(
        name: 'Bancolombia',
        institutionId: 'bancolombia',
        kind: 'credit_card',
        last4: '4521',
        balance: 1320000,
        creditLimit: 5000000,
        statementBalance: 1320000,
        minimumPayment: 180000,
        paymentDue: '2026-10-27',
      );
      ana.movement(id, 100000, kind: 'transfer', incoming: true);
      final a = accountFromServer(ana.find('accounts', id)!);
      expect(a.isCard, isTrue);
      expect(a.shortName, 'Tarjeta Bancolombia ••\u00A04521');
      expect(a.balance, 1220000);
      expect(a.minimumPayment, 80000);
      expect(a.monthlyMinimum, 180000);
      expect(a.statementBalance, 1220000);
      expect(a.paymentDue, DateTime(2026, 10, 27));
    });

    test('una en dólares', () {
      final a = read({'currency': 'USD', 'rate': 3406.91, 'balance': 340691});
      expect(a.currency, Currency.usd);
      expect(a.foreignBalance, closeTo(100, 0.001));
      // La tasa puede llegar como entero.
      expect(read({'rate': 1}).rate, 1.0);
    });

    test('un valor que esta versión no conoce no la tumba', () {
      final a = read({
        'kind': 'cripto',
        'status': 'algo_nuevo',
        'ownership': 'familia',
        'currency': 'BRL',
        'badge': null,
        'campo_nuevo': 1,
      });
      expect(a.kind, AccountKind.savings);
      expect(a.status, ConnectionStatus.manual);
      expect(a.ownership, Ownership.personal);
      expect(a.currency, Currency.cop);
      expect(a.initials, 'NE');
      expect(
        read({'status': 'algo_nuevo', 'keptBy': 'notices'}).status,
        ConnectionStatus.connected,
      );
    });
  });

  testWidgets('deslizar trae el saldo de hoy; sin red lo dice', (t) async {
    final nequi = ana.account(keptBy: 'notices');
    final phone = FakePhone(server);
    await phone.signIn(ana);
    final app = await phone.open(t);
    app.read(routerProvider).go(Routes.accounts);
    await t.pumpAndSettle();
    expect(find.textContaining(r'$850.000'), findsWidgets);

    Future<void> pull() async {
      await t.fling(
        find.byType(CustomScrollView).hitTestable().first,
        const Offset(0, 400),
        1200,
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      await t.pumpAndSettle();
    }

    ana.movement(nequi, 50000);
    await pull();
    expect(find.textContaining(r'$800.000'), findsWidgets);
    expect(find.text('Actualizamos tus cuentas'), findsOneWidget);

    server.offline = true;
    await pull();
    expect(
      find.text('No pudimos actualizar tus cuentas. Ves los últimos saldos.'),
      findsOneWidget,
    );
    expect(find.textContaining(r'$800.000'), findsWidgets);
    expect(app.read(accountsProvider).hasError, isTrue);
    await phone.close(t);
  });
}
