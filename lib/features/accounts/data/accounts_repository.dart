import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/live_stream.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/accounts/data/api_accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';

/// Fuente de las cuentas de la persona. La app solo depende de esta interfaz.
///
/// Su saldo cambia con los movimientos (ver `Ledger`): aquí no hay cómo sumarle
/// ni restarle, solo decir cuánto es ([sayBalance]).
abstract interface class AccountsRepository {
  /// Emite la lista actual y cada cambio.
  Stream<List<Account>> watch();

  /// Pide al banco los saldos de hoy.
  Future<void> sync();

  /// Conecta una entidad por Open Finance. Devuelve la cuenta creada.
  /// Lanza [ConnectionFailure] si el banco no responde o la rechaza.
  /// [ownership] dice si la plata es personal o del negocio.
  ///
  /// Si se pierde la respuesta, no se sabe si quedó. Repetir la misma solicitud
  /// con su [requestId] devuelve la cuenta que ya se creó en vez de otra igual.
  Future<Account> connect(
    Institution institution, {
    required bool payments,
    Ownership ownership = Ownership.personal,
    String? requestId,
  });

  /// Renueva el permiso de una cuenta cuyo acceso venció.
  Future<void> reconnect(String accountId);

  /// Agrega una cuenta registrada a mano (efectivo, cooperativas…). Con el
  /// mismo [requestId] devuelve la que ya se agregó.
  Future<Account> addManual({
    required String name,
    required AccountKind kind,
    required int balance,
    required Ownership ownership,
    String last4,
    Currency currency,
    String? requestId,
  });

  /// Quita la cuenta de Inti y revoca el permiso con el banco.
  Future<void> remove(String accountId);

  /// Activa o desactiva mover plata desde la cuenta (pide el permiso de
  /// pagos al banco al activarlo).
  Future<void> setPaymentsEnabled(String accountId, {required bool enabled});

  /// Pasa la cuenta a Personal o a Negocio. Los movimientos que ya tiene
  /// conservan la suya.
  Future<void> setOwnership(String accountId, Ownership ownership);

  /// La persona dice cuánto hay hoy en la cuenta, o cuánto debe si es una
  /// tarjeta. Lo que ya estaba anotado venía incluido en ese saldo: corregirlo
  /// o borrarlo después no lo mueve.
  Future<void> sayBalance(String accountId, int balance);
}

/// Lo que además necesitan las versiones locales: mover un saldo por
/// diferencia.
///
/// Un servidor no lo ofrece. Cambia el saldo en el mismo paso en que guarda el
/// movimiento: si la app lo pidiera aparte, una respuesta perdida lo dejaría
/// mal para siempre.
abstract interface class LocalAccounts implements AccountsRepository {
  /// Refleja en el saldo un movimiento (registrado a mano o un traslado).
  /// `delta` negativo es plata que sale de la cuenta.
  Future<void> applyDelta(String accountId, int delta);

  /// Deshace [applyDelta] con el mismo `delta`: la cuenta queda como si ese
  /// movimiento nunca se hubiera anotado.
  Future<void> revertDelta(String accountId, int delta);

  /// Cuántas veces ha dicho la persona el saldo de esa cuenta ([sayBalance]).
  int timesSaid(String accountId);
}

/// El banco no completó la conexión.
class ConnectionFailure implements Exception {
  const ConnectionFailure(this.message);

  /// Qué pasó, en palabras de la persona.
  final String message;

  @override
  String toString() => message;
}

final accountsRepositoryProvider = Provider<AccountsRepository>((ref) {
  final copy = ref.watch(serverCopyProvider);
  if (copy != null) return ApiAccountsRepository(copy);
  final repo = MockAccountsRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

/// Cuentas de la persona, en vivo.
final accountsProvider = StreamProvider<List<Account>>(
  (ref) => ref.watch(accountsRepositoryProvider).watch(),
);

/// Las cuentas que se pueden elegir. Con el negocio oculto, solo las
/// personales: lo que se guardara en una del negocio no saldría en ninguna
/// pantalla.
final visibleAccountsProvider = Provider<AsyncValue<List<Account>>>((ref) {
  final business = ref.watch(currentUserProvider.select((u) => u.hasBusiness));
  final accounts = ref.watch(accountsProvider);
  if (business) return accounts;
  // Conserva lo que ya se veía si una actualización falla.
  return combineAsync(
    [accounts],
    () => [
      for (final a in accounts.requireValue)
        if (a.ownership == Ownership.personal) a,
    ],
  );
});

/// Datos de prueba en memoria, coherentes con el resto de la app.
class MockAccountsRepository implements LocalAccounts {
  MockAccountsRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _items = demo ? _seed(now()) : const [];

  final DateTime Function() now;
  final Duration latency;
  List<Account> _items;
  final _changes = StreamController<List<Account>>.broadcast();

  @override
  Stream<List<Account>> watch() => liveStream(
    changes: _changes.stream,
    current: () => _items,
    latency: latency,
  );

  @override
  Future<void> sync() async {
    await Future<void>.delayed(latency * 2);
    final t = now();
    _items = [
      for (final a in _items)
        if (a.status == ConnectionStatus.connected)
          a.copyWith(lastSync: t)
        else
          a,
    ];
    _changes.add(_items);
  }

  @override
  Future<void> applyDelta(String accountId, int delta) async {
    _items = [
      for (final a in _items)
        if (a.id == accountId) a.applyDelta(delta) else a,
    ];
    _changes.add(_items);
  }

  @override
  Future<void> revertDelta(String accountId, int delta) async {
    _items = [
      for (final a in _items)
        if (a.id == accountId) a.revertDelta(delta) else a,
    ];
    _changes.add(_items);
  }

  int _seq = 0;

  /// Lo que se creó con cada `requestId`: repetir el envío no crea otra igual.
  final Map<String, String> _byRequest = {};

  void _emit() => _changes.add(List.unmodifiable(_items));

  Account? _made(String? requestId) {
    final id = _byRequest[requestId];
    return _items.where((a) => a.id == id).firstOrNull;
  }

  Account _create(Account account, String? requestId) {
    if (requestId != null) _byRequest[requestId] = account.id;
    _items = [..._items, account];
    _emit();
    return account;
  }

  @override
  Future<Account> connect(
    Institution institution, {
    required bool payments,
    Ownership ownership = Ownership.personal,
    String? requestId,
  }) async {
    await Future<void>.delayed(latency * 3);
    if (_made(requestId) case final made?) return made;
    if (!institution.available) {
      throw ConnectionFailure(
        '${institution.name} todavía no se conecta a Inti.',
      );
    }
    // Simulación: Lulo Bank no responde (para ver el estado de error).
    if (institution.id == 'lulo') {
      throw const ConnectionFailure(
        'Lulo Bank no respondió. Puede ser algo temporal de su lado.',
      );
    }
    return _create(
      Account(
        id: '${institution.id}-${_seq++}',
        institution: institution.name,
        badge: institution.badge,
        kind: institution.kind,
        last4: (1000 + institution.name.length * 731 % 9000).toString(),
        ownership: ownership,
        balance: 640000 + institution.name.length * 15000,
        status: ConnectionStatus.connected,
        lastSync: now(),
        paymentsEnabled: payments && institution.supportsPayments,
      ),
      requestId,
    );
  }

  @override
  Future<void> reconnect(String accountId) async {
    await Future<void>.delayed(latency * 3);
    _items = [
      for (final a in _items)
        if (a.id == accountId)
          a.copyWith(status: ConnectionStatus.connected, lastSync: now())
        else
          a,
    ];
    _emit();
  }

  @override
  Future<Account> addManual({
    required String name,
    required AccountKind kind,
    required int balance,
    required Ownership ownership,
    String last4 = '',
    Currency currency = Currency.cop,
    String? requestId,
  }) async {
    await Future<void>.delayed(latency);
    if (_made(requestId) case final made?) return made;
    return _create(
      Account(
        id: 'manual-${_seq++}',
        institution: name.trim(),
        kind: kind,
        last4: last4,
        ownership: ownership,
        balance: balance,
        status: ConnectionStatus.manual,
        lastSync: now(),
        currency: currency,
        rate: ExchangeRates.of(currency),
      ),
      requestId,
    );
  }

  @override
  Future<void> remove(String accountId) async {
    await Future<void>.delayed(latency);
    _items = _items.where((a) => a.id != accountId).toList();
    _emit();
  }

  @override
  Future<void> setPaymentsEnabled(
    String accountId, {
    required bool enabled,
  }) async {
    await Future<void>.delayed(latency);
    _items = [
      for (final a in _items)
        if (a.id == accountId) a.copyWith(paymentsEnabled: enabled) else a,
    ];
    _emit();
  }

  @override
  Future<void> setOwnership(String accountId, Ownership ownership) async {
    await Future<void>.delayed(latency);
    _items = [
      for (final a in _items)
        if (a.id == accountId) a.copyWith(ownership: ownership) else a,
    ];
    _emit();
  }

  final Map<String, int> _said = {};

  @override
  int timesSaid(String accountId) => _said[accountId] ?? 0;

  @override
  Future<void> sayBalance(String accountId, int balance) async {
    await Future<void>.delayed(latency);
    _said[accountId] = timesSaid(accountId) + 1;
    _items = [
      for (final a in _items)
        if (a.id == accountId)
          a.copyWith(
            balance: balance,
            // Del corte no puede faltar más de lo que se debe.
            statementBalance: a.statementBalance == null
                ? null
                : math.min(a.statementBalance!, math.max(0, balance)),
            lastSync: now(),
          )
        else
          a,
    ];
    _emit();
  }

  void dispose() => unawaited(_changes.close());

  static List<Account> _seed(DateTime now) {
    final today = dateOnly(now);
    return [
      Account(
        id: 'bancolombia',
        paymentsEnabled: true,
        badge: 'BC',
        institution: 'Bancolombia',
        kind: AccountKind.savings,
        last4: '4521',
        ownership: Ownership.personal,
        balance: 3200000,
        status: ConnectionStatus.connected,
        lastSync: now.subtract(const Duration(minutes: 5)),
      ),
      Account(
        id: 'nequi',
        paymentsEnabled: true,
        badge: 'NQ',
        institution: 'Nequi',
        kind: AccountKind.wallet,
        last4: '8901',
        ownership: Ownership.personal,
        balance: 850000,
        status: ConnectionStatus.connected,
        lastSync: now.subtract(const Duration(minutes: 12)),
      ),
      Account(
        id: 'davivienda',
        badge: 'DV',
        institution: 'Davivienda',
        kind: AccountKind.checking,
        last4: '7710',
        ownership: Ownership.business,
        balance: 2300000,
        status: ConnectionStatus.needsReconnect,
        lastSync: now.subtract(const Duration(days: 2)),
      ),
      Account(
        id: 'daviplata',
        paymentsEnabled: true,
        badge: 'DP',
        institution: 'Daviplata',
        kind: AccountKind.wallet,
        last4: '3320',
        ownership: Ownership.business,
        balance: 1450000,
        status: ConnectionStatus.connected,
        lastSync: now.subtract(const Duration(hours: 1)),
      ),
      Account(
        id: 'visa',
        badge: 'BC',
        institution: 'Bancolombia',
        nickname: 'Visa',
        kind: AccountKind.creditCard,
        last4: '4521',
        ownership: Ownership.personal,
        balance: 1320000,
        creditLimit: 5000000,
        statementBalance: 1320000,
        minimumPayment: 180000,
        interestRate: 0.27,
        paymentDue: today.add(const Duration(days: 3)),
        status: ConnectionStatus.connected,
        lastSync: now.subtract(const Duration(minutes: 5)),
      ),
      Account(
        id: 'nu',
        badge: 'NU',
        institution: 'Nu',
        nickname: 'Mastercard',
        kind: AccountKind.creditCard,
        last4: '8812',
        ownership: Ownership.personal,
        balance: 450000,
        creditLimit: 3000000,
        statementBalance: 450000,
        minimumPayment: 45000,
        interestRate: 0.24,
        paymentDue: today.add(const Duration(days: 27)),
        status: ConnectionStatus.connected,
        lastSync: now.subtract(const Duration(minutes: 30)),
      ),
    ];
  }
}
