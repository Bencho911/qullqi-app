import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// Las cuentas en el servidor. Los saldos los mueve él, en el mismo paso en que
/// guarda cada movimiento.
class ApiAccountsRepository implements AccountsRepository {
  const ApiAccountsRepository(this._copy);

  final ServerCopy _copy;

  @override
  Stream<List<Account>> watch() =>
      _copy.watch(ServerList.accounts, accountFromServer);

  /// Lo que hay es lo último que dijo la persona o que avisó el banco:
  /// actualizar es pedir lo que cambió.
  @override
  Future<void> sync() => _copy.refresh();

  /// Falta conectar lo que escribe: por ahora falla, para que nadie crea que
  /// quedó guardado.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(
    UnsupportedError('Todavía no se guarda en el servidor'),
  );
}

const Map<String, AccountKind> _kinds = {
  'savings': AccountKind.savings,
  'checking': AccountKind.checking,
  'wallet': AccountKind.wallet,
  'cash': AccountKind.cash,
  'credit_card': AccountKind.creditCard,
};

const Map<String, ConnectionStatus> _statuses = {
  'manual': ConnectionStatus.manual,
  'connected': ConnectionStatus.connected,
  'needs_reconnect': ConnectionStatus.needsReconnect,
};

/// Una cuenta como llega del servidor.
Account accountFromServer(Json j) => Account(
  id: j['id']! as String,
  institution: j['institution']! as String,
  badge: j['badge'] as String?,
  nickname: j['nickname'] as String?,
  kind: j.pick('kind', _kinds, orElse: AccountKind.savings),
  last4: j['last4'] as String? ?? '',
  ownership: j.pick(
    'ownership',
    Ownership.values.asNameMap(),
    orElse: Ownership.personal,
  ),
  balance: j.pesos('balance')!,
  currency: j.pick('currency', {
    for (final c in Currency.values) c.code: c,
  }, orElse: Currency.cop),
  rate: j.decimal('rate') ?? 1,
  status: j.pick(
    'status',
    _statuses,
    orElse: j['keptBy'] == 'notices'
        ? ConnectionStatus.connected
        : ConnectionStatus.manual,
  ),
  lastSync: j.instant('lastSync')!,
  creditLimit: j.pesos('creditLimit'),
  statementBalance: j.pesos('statementBalance'),
  minimumPayment: j.pesos('minimumPayment'),
  askedMinimum: j.pesos('askedMinimum'),
  paymentDue: j.day('paymentDue'),
  interestRate: j.decimal('interestRate'),
);
