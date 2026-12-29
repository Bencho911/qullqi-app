import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/data/api_accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/add/data/receipt_reader.dart';
import 'package:inti/features/auth/data/api_auth_repository.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/move_money/data/money_mover.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/networth/data/net_worth_provider.dart';
import 'package:inti/features/profile/data/api_devices_repository.dart';
import 'package:inti/features/profile/data/devices_repository.dart';
import 'package:inti/features/transactions/data/api_transactions_repository.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

/// Con el servidor, nada de lo inventado.
void main() {
  late FakePhone phone;
  late ProviderContainer app;

  setUp(() async {
    phone = FakePhone(FakeServer());
    app = await phone.run();
  });

  tearDown(() => phone.stop());

  test('la demostración queda apagada, y cada parte habla con él', () {
    expect(app.read(demoDataProvider), isFalse);
    expect(app.read(authRepositoryProvider), isA<ApiAuthRepository>());
    expect(app.read(accountsRepositoryProvider), isA<ApiAccountsRepository>());
    expect(
      app.read(transactionsRepositoryProvider),
      isA<ApiTransactionsRepository>(),
    );
    expect(app.read(devicesRepositoryProvider), isA<ApiDevicesRepository>());
  });

  test('sin la dirección, todo es como siempre', () {
    final demo = ProviderContainer();
    addTearDown(demo.dispose);
    expect(demo.read(apiBaseUrlProvider), isNull);
    expect(demo.read(demoDataProvider), isTrue);
    expect(demo.read(authRepositoryProvider), isA<MockAuthRepository>());
    expect(
      demo.read(accountsRepositoryProvider),
      isA<MockAccountsRepository>(),
    );
    expect(demo.read(devicesRepositoryProvider), isA<MockDevicesRepository>());
    expect(demo.read(moneyMoverProvider), isA<MockMoneyMover>());
  });

  test('no simula mover plata', () {
    final account = Account(
      id: 'a',
      institution: 'Nequi',
      kind: AccountKind.wallet,
      last4: '',
      ownership: Ownership.personal,
      balance: 1,
      status: ConnectionStatus.connected,
      lastSync: DateTime(2026),
    );
    expect(
      app
          .read(moneyMoverProvider)
          .move(from: account, to: account, amount: 1000),
      throwsA(isA<MoveNotSent>()),
    );
  });

  test('ni inventa una factura leída, ni una historia de patrimonio', () {
    expect(
      app.read(receiptReaderProvider).read(),
      throwsA(isA<UnsupportedError>()),
    );
    expect(app.read(netWorthHistoryProvider).hasValue, isTrue);
    expect(app.read(netWorthHistoryProvider).value, isNull);
  });
}
