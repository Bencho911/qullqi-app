import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/data/uuid.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/accounts/data/api_accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/api_transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

/// Lo que la app da por cierto del servidor (su `docs/CONTRATO.md`).
///
/// Corre contra el servidor falso, para que no se aleje del de verdad, y contra
/// el de verdad si se le dice dónde está. Tiene que ser uno de desarrollo
/// (`INTI_ENV=local`), donde el código es siempre 123456:
///
/// ```bash
/// flutter test --dart-define=INTI_TEST_SERVER=http://127.0.0.1:3000 \
///   test/core/api/contract_test.dart
/// ```
void main() {
  final fake = FakeServer();
  _contract(
    'El servidor falso',
    Uri.parse('https://api.inti.app'),
    () => fake.client,
    (email) => fake.mail.lastWhere((m) => m.to == email).secret,
  );
  const real = String.fromEnvironment('INTI_TEST_SERVER');
  if (real.isNotEmpty) {
    _contract(
      'El servidor de verdad',
      Uri.parse(real),
      IOClient.new,
      (_) => '123456',
    );
  }
}

/// Un teléfono que habla con el servidor.
class _Phone {
  _Phone(Uri base, http.Client client)
    : api = ApiClient(base: base, http: client, storage: MemoryVault());

  final ApiClient api;
  final String installation = newUuid();
  late final ServerCopy copy = ServerCopy(api, MemoryCopyStore());
  late AppUser user;

  Json get device => {
    'installationId': installation,
    'platform': 'android',
    'name': 'Teléfono Android',
    'isTablet': false,
    'appVersion': '0.1.0',
  };

  Future<void> enter(Object? session) async {
    await api.openSession(session! as Json);
    user = AppUser.fromServer((session as Json)['user']! as Json);
    await copy.open(user.id);
    await copy.refresh();
  }

  Future<void> signIn(String email, [String password = _password]) async =>
      await enter(
        await api.unsigned('/auth/sign-in', {
          'email': email,
          'password': password,
          'device': device,
        }),
      );

  List<Account> get accounts =>
      copy.all(ServerList.accounts, accountFromServer);

  Account account(String id) => accounts.firstWhere((a) => a.id == id);

  List<Transaction> get movements =>
      copy.all(ServerList.transactions, transactionFromServer);
}

const _password = 'tres-palabras-Raras-91';

Matcher fails(int status, String code) => throwsA(
  isA<ApiException>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.code, 'code', code)
      .having((e) => e.message, 'message', isNotEmpty),
);

void _contract(
  String name,
  Uri base,
  http.Client Function() client,
  String Function(String email) codeFor,
) {
  _Phone phone() => _Phone(base, client());
  var count = 0;
  String someone() =>
      'persona${++count}-${DateTime.now().microsecondsSinceEpoch}@correo.co';

  Json signUp(String email, {String password = _password}) => {
    'fullName': 'Ana Rojas',
    'email': email,
    'password': password,
    'hasBusiness': false,
    'consents': [
      for (final doc in ['terms', 'data']) {'doc': doc, 'version': '2026-12'},
    ],
  };

  /// Crea una cuenta y entra.
  Future<(_Phone, String email)> newPerson() async {
    final p = phone();
    final email = someone();
    final started = await p.api.unsigned('/auth/sign-up', signUp(email));
    final path = '/auth/sign-up/${(started! as Json)['signUpId']}';
    await p.api.unsigned('$path/code', {'phone': '3105550142'});
    await p.enter(
      await p.api.unsigned('$path/verify', {
        'code': codeFor(email),
        'device': p.device,
      }),
    );
    return (p, email);
  }

  Future<String> wallet(_Phone p, {int balance = 850000}) async =>
      (await p.copy.change(
            'POST',
            '/accounts',
            body: {
              'name': 'Nequi',
              'institutionId': 'nequi',
              'kind': 'wallet',
              'ownership': 'personal',
              'balance': balance,
            },
          ))['createdId']!
          as String;

  Json expense(String account, {String? id, int amount = 50000}) => {
    'id': id ?? 'm-${newUuid()}',
    'kind': 'expense',
    'amount': amount,
    'accountId': account,
    'categoryId': 'mercado',
    'ownership': 'personal',
    'title': 'Éxito',
    'date': '2026-10-24T19:00:00.000Z',
  };

  group(name, () {
    test(
      'registro: el código llega al correo y la cuenta empieza vacía',
      () async {
        final p = phone();
        final email = someone();
        final started = await p.api.unsigned('/auth/sign-up', signUp(email));
        final path = '/auth/sign-up/${(started! as Json)['signUpId']}';
        final sent = await p.api.unsigned('$path/code', {
          'phone': '3105550142',
        });
        expect(sent, {
          'channel': 'email',
          'to': 'p••@correo.co',
          'resendAfter': 30,
        });
        await expectLater(
          p.api.unsigned('$path/code', {'phone': '3105550142'}),
          fails(429, 'code_wait'),
        );
        final verify = {'code': codeFor(email), 'device': p.device};
        final wrong = verify['code'] == '000000' ? '000001' : '000000';
        await expectLater(
          p.api.unsigned('$path/verify', {...verify, 'code': wrong}),
          fails(422, 'code_wrong'),
        );
        await p.enter(await p.api.unsigned('$path/verify', verify));
        expect(p.user.fullName, 'Ana Rojas');
        expect(p.user.email, email);
        expect(p.user.phone, '+57 310 555 0142');
        expect(p.copy.only(ServerList.user)!['id'], p.user.id);
        expect(p.copy.only(ServerList.settings), {
          'noticesOff': <Object?>[],
          'taxDocument': null,
        });
        expect(p.accounts, isEmpty);
        // Se perdió la respuesta: con el mismo código, la misma cuenta.
        final again = await p.api.unsigned('$path/verify', verify);
        expect(((again! as Json)['user']! as Json)['id'], p.user.id);
      },
    );

    test('registro: por qué no se puede', () async {
      final (p, email) = await newPerson();
      Future<Object?> ask(Json body) => p.api.unsigned('/auth/sign-up', body);
      await expectLater(ask(signUp(email)), fails(409, 'email_taken'));
      await expectLater(
        ask(signUp(someone(), password: '1234')),
        fails(400, 'weak_password'),
      );
      await expectLater(ask(signUp('peña@correo.co')), fails(400, 'bad_email'));
      await expectLater(
        ask({...signUp(someone()), 'consents': <Object?>[]}),
        fails(400, 'consent_missing'),
      );
      await expectLater(
        p.api.unsigned('/auth/sign-up/${newUuid()}/code', {
          'phone': '3105550142',
        }),
        fails(410, 'sign_up_expired'),
      );
    });

    test('entrar: la contraseña, y una sola sesión por teléfono', () async {
      final (p, email) = await newPerson();
      await expectLater(
        p.signIn(email, 'otra-cosa-92'),
        fails(401, 'bad_credentials'),
      );
      await p.signIn(email.toUpperCase());
      final devices = (await p.api.get('/me/devices'))! as List;
      expect(devices, hasLength(1));
      final me = devices.single as Json;
      expect(me['name'], 'Teléfono Android');
      expect(me['current'], isTrue);
      expect(me['isTablet'], isFalse);
      expect(me.instant('lastSeenAt'), isNotNull);
    });

    test('renovar: el mismo permiso sirve otra vez si se perdió la respuesta; '
        'copiado, cierra la sesión', () async {
      final (p, email) = await newPerson();
      Future<Json> renew(Object? token) async =>
          (await p.api.unsigned('/auth/refresh', {'refreshToken': token}))!
              as Json;
      final session =
          (await p.api.unsigned('/auth/sign-in', {
                'email': email,
                'password': _password,
                'device': p.device,
              }))!
              as Json;
      final first = await renew(session['refreshToken']);
      final second = await renew(session['refreshToken']);
      expect(second['refreshToken'], isNot(first['refreshToken']));
      final third = await renew(second['refreshToken']);
      await expectLater(
        renew(session['refreshToken']),
        fails(401, 'session_closed'),
      );
      await expectLater(
        renew(third['refreshToken']),
        fails(401, 'session_closed'),
      );
    });

    test('salir: el servidor deja de recibir esa sesión', () async {
      final (p, _) = await newPerson();
      await p.api.unsigned('/auth/sign-out', {'refreshToken': 'no-existe'});
      await p.api.signOut();
      await p.api.tellSignOuts();
      await expectLater(p.api.get('/changes'), fails(401, 'session_closed'));
    });

    test('dos teléfonos: lo que cambia en uno llega al otro, y se puede cerrar '
        'desde el otro', () async {
      final (a, email) = await newPerson();
      final b = phone();
      await b.signIn(email);
      final nequi = await wallet(a);
      expect(b.accounts, isEmpty);
      await b.copy.refresh();
      expect(b.account(nequi).balance, 850000);
      var told = 0;
      b.api.onClosed = () => told++;
      expect(await a.api.send('POST', '/me/devices/close-others'), {
        'closed': 1,
      });
      await expectLater(b.copy.refresh(), fails(401, 'session_closed'));
      expect(told, 1);
      await a.copy.refresh();
    });

    test('una cuenta y un gasto: el saldo lo mueve el servidor', () async {
      final (p, _) = await newPerson();
      final nequi = await wallet(p);
      final account = p.account(nequi);
      expect(account.shortName, 'Nequi');
      expect(account.badge, 'NQ');
      expect(account.kind, AccountKind.wallet);
      expect(account.status, ConnectionStatus.manual);
      final body = expense(nequi);
      final key = newUuid();
      expect(
        await p.copy.change('POST', '/transactions', body: body, key: key),
        isEmpty,
      );
      expect(p.account(nequi).balance, 800000);
      final t = p.movements.single;
      expect(t.id, body['id']);
      expect(t.title, 'Éxito');
      expect(t.date, DateTime(2026, 10, 24, 14));
      expect(t.source, TransactionSource.manual);
      // El mismo envío no lo repite; con otros datos, no lo acepta.
      expect(
        await p.copy.change('POST', '/transactions', body: body, key: key),
        {'repeated': true},
      );
      expect(p.account(nequi).balance, 800000);
      await expectLater(
        p.copy.change(
          'POST',
          '/transactions',
          body: expense(nequi, amount: 1),
          key: key,
        ),
        fails(409, 'key_reused'),
      );
      // Con otra llave, el mismo movimiento ya estaba.
      expect(await p.copy.change('POST', '/transactions', body: body), {
        'alreadyDone': true,
      });
    });

    test('cambiar, borrar y devolver un movimiento', () async {
      final (p, _) = await newPerson();
      final nequi = await wallet(p);
      final cash =
          (await p.copy.change(
                'POST',
                '/accounts',
                body: {
                  'name': 'Efectivo',
                  'kind': 'cash',
                  'ownership': 'personal',
                  'balance': 20000,
                },
              ))['createdId']!
              as String;
      final body = expense(nequi, amount: 60000);
      final path = '/transactions/${body['id']}';
      await p.copy.change('POST', '/transactions', body: body);
      await p.copy.change(
        'PATCH',
        path,
        body: {
          'set': {'kind': 'transfer', 'counterpartId': cash},
        },
      );
      expect(p.account(cash).balance, 80000);
      expect(p.movements.single.category, Categories.internal);
      await p.copy.change('DELETE', path);
      expect(p.movements, isEmpty);
      expect(p.account(cash).balance, 20000);
      expect(p.account(nequi).balance, 850000);
      await expectLater(
        p.copy.change('POST', '/transactions', body: body),
        fails(409, 'movement_deleted'),
      );
      await p.copy.change('POST', '$path/restore');
      expect(p.movements.single.isTransfer, isTrue);
      expect(p.account(cash).balance, 80000);
      await p.copy.change('DELETE', '/accounts/$cash');
      expect(p.accounts.map((a) => a.id), [nequi]);
      await expectLater(
        p.copy.change('POST', '/transactions', body: expense(cash)),
        fails(404, 'account_gone'),
      );
    });

    test('una tarjeta: pagar baja la deuda, el corte y el mínimo', () async {
      final (p, _) = await newPerson();
      final id =
          (await p.copy.change(
                'POST',
                '/accounts',
                body: {
                  'name': 'Bancolombia',
                  'institutionId': 'bancolombia',
                  'nickname': 'Visa',
                  'kind': 'credit_card',
                  'last4': '4521',
                  'ownership': 'personal',
                  'balance': 1320000,
                  'creditLimit': 5000000,
                  'statementBalance': 1320000,
                  'minimumPayment': 180000,
                  'paymentDue': '2026-10-27',
                  'interestRate': 0.27,
                },
              ))['createdId']!
              as String;
      await p.copy.change(
        'POST',
        '/transactions',
        body: {
          ...expense(id, amount: 100000),
          'kind': 'transfer',
          'categoryId': 'traslado',
          'incoming': true,
        },
      );
      final card = p.account(id);
      expect(card.balance, 1220000);
      expect(card.statementBalance, 1220000);
      expect(card.minimumPayment, 80000);
      expect(card.monthlyMinimum, 180000);
      expect(card.paymentDue, DateTime(2026, 10, 27));
      expect(card.interestRate, 0.27);
    });

    test('los cambios llegan por páginas, también lo borrado', () async {
      final (p, _) = await newPerson();
      final nequi = await wallet(p);
      final gone = expense(nequi);
      await p.copy.change('POST', '/transactions', body: gone);
      await p.copy.refresh();
      final b = phone();
      await b.signIn(p.user.email);
      expect(b.movements, hasLength(1));
      await p.copy.change('DELETE', '/transactions/${gone['id']}');
      for (var i = 0; i < 3; i++) {
        await p.copy.change('POST', '/transactions', body: expense(nequi));
      }
      // De a uno, para que haya varias páginas.
      final seen = <Object?>{};
      String? cursor;
      for (var more = true; more;) {
        final page =
            (await p.api.get(
                  '/changes',
                  query: {'limit': '1', 'after': ?cursor},
                ))!
                as Json;
        cursor = page['cursor']! as String;
        more = page['more']! as bool;
        for (final t in (page['transactions'] as List?) ?? const <Object?>[]) {
          seen.add((t! as Json)['id']);
        }
      }
      expect(seen, p.movements.map((t) => t.id).toSet());
      await b.copy.refresh();
      expect(
        b.movements.map((t) => t.id).toSet(),
        p.movements.map((t) => t.id).toSet(),
      );
      await expectLater(
        p.api.get('/changes', query: {'after': 'eso-no-es', 'limit': '10'}),
        fails(400, 'bad_cursor'),
      );
    });

    test('perfil, ajustes y respuestas', () async {
      final (p, _) = await newPerson();
      await p.copy.change(
        'PATCH',
        '/me',
        body: {'phone': '3001112233', 'hasBusiness': true},
      );
      final user = AppUser.fromServer(p.copy.only(ServerList.user)!);
      expect(user.phone, '+57 300 111 2233');
      expect(user.hasBusiness, isTrue);
      expect(user.fullName, 'Ana Rojas');

      Future<void> settings(Json body) =>
          p.copy.change('PATCH', '/me/settings', body: body);
      await settings({
        'noticesOff': ['budgets'],
      });
      await settings({
        'taxDocument': {'type': 'cedula', 'last2': '21'},
      });
      expect(p.copy.only(ServerList.settings), {
        'noticesOff': ['budgets'],
        'taxDocument': {'type': 'cedula', 'last2': '21'},
      });
      await settings({'taxDocument': null});
      expect(p.copy.only(ServerList.settings)!['taxDocument'], isNull);

      Future<void> answers(List<String> add, List<String> remove) =>
          p.copy.change(
            'POST',
            '/answers',
            body: {'kind': 'recurring', 'add': add, 'remove': remove},
          );
      await answers(['netflix|personal', 'gym'], []);
      await answers([], ['gym']);
      final [answer] = p.copy.all(ServerList.answers, (j) => j);
      expect(answer['id'], 'recurring:netflix|personal');
      expect(answer['kind'], 'recurring');
      expect(answer['key'], 'netflix|personal');
      expect(answer.instant('at'), isNotNull);
    });

    test('eliminar la cuenta, y repetirlo', () async {
      final (p, email) = await newPerson();
      await p.api.renew();
      await p.api.send('DELETE', '/me');
      // Se había perdido la respuesta.
      await p.api.send('DELETE', '/me');
      await expectLater(p.signIn(email), fails(401, 'bad_credentials'));
      // Y ese correo queda libre.
      await p.api.unsigned('/auth/sign-up', signUp(email));
    });
  });
}
