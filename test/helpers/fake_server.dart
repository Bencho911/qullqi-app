import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:inti/core/api/json.dart';
import 'package:inti/core/clock/colombia.dart';
import 'package:inti/core/data/uuid.dart';

import 'pump.dart' show testNow;

/// Un servidor de Inti en memoria, con las reglas de su `docs/CONTRATO.md`:
/// `/auth`, `/me`, `/answers`, `/changes`, cuentas y movimientos.
///
/// ```dart
/// final server = FakeServer();
/// final ana = server.person();
/// final nequi = ana.account(balance: 850000);
///
/// server.offline = true;                      // el teléfono se quedó sin red
/// server.next(Fault.lost, on: 'POST');        // guarda, y la respuesta se pierde
/// ana.closeSessions();                        // la cerraron desde otro teléfono
/// ```
///
/// Es exigente con lo que recibe: un envío sin llave, un instante sin zona o un
/// valor que no existe responden el mismo error que daría el de verdad.
///
/// Para probar otra parte (facturas, metas…) basta agregar sus rutas:
///
/// ```dart
/// server.on('POST', '/budgets', (turn) {
///   final id = newUuid();
///   turn.put('budgets', {'id': id, ...turn.body, 'order': turn.order()});
///   return {'createdId': id};
/// });
/// ```
class FakeServer {
  FakeServer() {
    _authRoutes();
    _personRoutes();
    _moneyRoutes();
  }

  /// Por dónde le habla la app: va en `httpClientProvider`.
  late final http.Client client = _Wire(this);

  /// La hora del servidor. Empieza en la de las pruebas (`testNow`).
  DateTime now = instantOf(testNow);

  /// Los pedidos que llegaron, también los que fallaron después.
  final calls = <FakeCall>[];

  /// Los correos que envió: el código del registro y los enlaces.
  final mail = <({String to, String what, String secret})>[];

  final people = <FakePerson>[];

  /// El teléfono no tiene red: nada sale.
  bool offline = false;

  /// Lo que se demora cada respuesta.
  Duration delay = Duration.zero;

  /// Cambia si se restaura una copia de la base (ver [restoreBackup]).
  String _epoch = 'e1';

  final _routes = <_Route>[];
  final _faults = <_Fault>[];

  /// Los próximos [times] pedidos fallan así. [on] escoge cuáles, por el
  /// principio de "POST /transactions".
  void next(Fault fault, {int times = 1, String on = ''}) =>
      _faults.add(_Fault(fault, times, on));

  /// Los próximos [times] pedidos que empiecen por [on] responden [error], sin
  /// hacer nada.
  void fail(String on, FakeError error, {int times = 1}) =>
      _faults.add(_Fault(Fault.refused, times, on, error));

  /// Los pedidos que llegaron y empiezan así: "GET /changes".
  List<FakeCall> callsTo(String what) => [
    for (final c in calls)
      if ('$c'.startsWith(what)) c,
  ];

  /// Una persona con su cuenta ya creada.
  FakePerson person({
    String fullName = 'Ana Rojas',
    String email = 'ana@correo.co',
    String password = 'Clave2026!',
    String phone = '3105550142',
    bool hasBusiness = false,
  }) {
    final p = FakePerson._(this, email: email, password: password);
    people.add(p);
    p
      ..put('user', {
        'id': p.id,
        'fullName': fullName,
        'email': email,
        'phone': phone,
        'hasBusiness': hasBusiness,
        'createdAt': iso(now),
      })
      ..put('settings', {'noticesOff': <String>[], 'taxDocument': null});
    return p;
  }

  /// Se restauró una copia de la base: lo que los teléfonos creen saber pudo no
  /// haber pasado, y los turnos vuelven a empezar.
  void restoreBackup() {
    _epoch = '$_epoch+';
    for (final p in people) {
      p._seq = 1;
      p._changed.updateAll((_, _) => 1);
    }
  }

  /// Vencen los permisos de 15 minutos. El que renueva sigue sirviendo.
  void expireAccess() {
    for (final p in people) {
      for (final s in p.sessions) {
        s._access.clear();
      }
    }
  }

  /// Una ruta más de la persona. Lo que devuelve va en `result`.
  ///
  /// [path] puede llevar partes con nombre: `/invoices/:id/payment`, que se leen
  /// con `turn.params['id']`.
  void on(String method, String path, Json? Function(FakeTurn turn) work) =>
      _route(method, path, (call) => _answer(call, work));

  /// Una ruta que responde siempre [json], tal cual.
  void raw(String method, String path, Json json) =>
      _route(method, path, (_) => FakeReply(200, json));

  // ------------------------------------------------------------- Por dentro

  void _route(String method, String path, FakeReply Function(FakeCall) work) {
    final names = <String>[];
    final pattern = path.replaceAllMapped(RegExp(':([a-zA-Z]+)'), (m) {
      names.add(m[1]!);
      return '([^/]+)';
    });
    // La última manda: una prueba puede cambiar una ruta que ya existe.
    _routes.insert(0, _Route(method, RegExp('^$pattern\$'), names, work));
  }

  FakeReply _handle(FakeCall call, [FakeError? error]) {
    try {
      if (error != null) throw error;
      for (final r in _routes) {
        final match = r.pattern.firstMatch(call.path);
        if (match == null || r.method != call.method) continue;
        call.params.addAll({
          for (final (i, name) in r.names.indexed)
            name: Uri.decodeComponent(match[i + 1]!),
        });
        return r.work(call);
      }
      throw const FakeError(404, 'not_found', 'Eso ya no está en Inti.');
    } on FakeError catch (e) {
      return FakeReply(
        e.status,
        {
          'code': e.code,
          'message': e.message,
          'details': ?e.details,
          'requestId': 'r-${calls.length}',
        },
        {if (e.wait case final s?) 'retry-after': '$s'},
      );
    }
  }

  /// Quién hace el pedido.
  FakeSession _signed(FakeCall call) {
    final token = call.token;
    for (final p in people) {
      for (final s in p.sessions) {
        if (token != null && s._access.contains(token)) {
          if (s.closed) throw _sessionClosed;
          return s;
        }
      }
    }
    throw const FakeError(
      401,
      'token_expired',
      'Tu sesión venció. Entra otra vez.',
    );
  }

  static const _sessionClosed = FakeError(
    401,
    'session_closed',
    'Tu sesión se cerró. Entra otra vez.',
  );

  /// Un cambio: se hace una sola vez por llave, y responde cómo quedó.
  FakeReply _answer(FakeCall call, Json? Function(FakeTurn turn) work) {
    final person = _signed(call).person;
    final key = call.key ?? '';
    if (key.length < 8 || key.length > 200) {
      throw const FakeError(400, 'key_required', 'Falta el número del envío.');
    }
    final what = '$call ${jsonEncode(call.body)}';
    final before = person._operations[key];
    if (before != null) {
      if (before.what != what) {
        throw const FakeError(
          409,
          'key_reused',
          'Ese envío ya se hizo con otros datos. Vuelve a intentarlo.',
        );
      }
      return FakeReply(200, {
        ...person._package(before.refs),
        'result': {...before.result, 'repeated': true},
      });
    }
    late Json result;
    final refs = person.turn((turn) {
      result = work(turn.._call = call) ?? const {};
      if (turn.reopened.isNotEmpty) {
        result = {...result, 'reopened': turn.reopened};
      }
    });
    person._operations[key] = (what: what, refs: refs, result: result);
    return FakeReply(call.method == 'POST' ? 201 : 200, {
      ...person._package(refs),
      'result': result,
    });
  }

  // ----------------------------------------------------------------- Entrar

  final _signUps = <String, _SignUp>{};
  final _wrongPasswords = <String, int>{};

  void _authRoutes() {
    _route('POST', '/auth/sign-up', (call) {
      final email = call.text('email').toLowerCase();
      if (!RegExp(r'^[\x21-\x7e]+@[^@\s]+\.[a-z]{2,}$').hasMatch(email)) {
        throw const FakeError(
          400,
          'bad_email',
          'Revisa el correo: no lleva tildes ni espacios.',
        );
      }
      if (people.any((p) => p.email == email)) {
        throw const FakeError(
          409,
          'email_taken',
          'Ya hay una cuenta con este correo.',
        );
      }
      if (call.text('password').length < 8) {
        throw const FakeError(
          400,
          'weak_password',
          'Usa al menos 8 caracteres en tu contraseña.',
        );
      }
      final consents = [
        for (final c in (call.body['consents'] as List?) ?? const <Object?>[])
          if (c case {'doc': final String doc, 'version': final String _}) doc,
      ];
      if (!consents.contains('terms') || !consents.contains('data')) {
        throw const FakeError(
          400,
          'consent_missing',
          'Falta aceptar los términos y la autorización de datos.',
        );
      }
      final id = newUuid();
      _signUps[id] = _SignUp(
        call.text('fullName'),
        email,
        call.text('password'),
        business: call.flag('hasBusiness'),
        expires: now.add(const Duration(hours: 24)),
      );
      return FakeReply(201, {
        'signUpId': id,
        'expiresAt': iso(_signUps[id]!.expires),
      });
    });

    _route('POST', '/auth/sign-up/:id/code', (call) {
      final s = _signUp(call);
      if (s.done != null) throw _alreadyCreated;
      final phone = call.text('phone');
      if (!RegExp(r'^3\d{9}$').hasMatch(phone)) throw invalid('phone');
      final last = s.sentAt;
      if (last != null && now.difference(last).inSeconds < 30) {
        throw const FakeError(
          429,
          'code_wait',
          'Espera 30 segundos para pedir otro código.',
          wait: 30,
        );
      }
      s
        ..phone = phone
        ..code = '${100000 + math.Random(mail.length).nextInt(900000)}'
        ..sentAt = now
        ..wrong = 0;
      mail.add((to: s.email, what: 'código', secret: s.code!));
      final [name, domain] = s.email.split('@');
      return FakeReply(202, {
        'channel': 'email',
        'to': '${name[0]}••@$domain',
        'resendAfter': 30,
      });
    });

    _route('POST', '/auth/sign-up/:id/verify', (call) {
      final s = _signUp(call);
      final device = _device(call);
      final done = s.done;
      if (done != null) {
        // Se había perdido la respuesta: otra sesión de la misma cuenta.
        final repeats =
            call.text('code') == s.code &&
            now.difference(s.doneAt!).inMinutes < 15;
        if (repeats) return FakeReply(201, done._signIn(device));
        throw _alreadyCreated;
      }
      if (s.code == null || now.difference(s.sentAt!).inMinutes >= 10) {
        throw const FakeError(
          410,
          'code_expired',
          'Ese código venció. Pide otro.',
        );
      }
      if (s.wrong >= 5) {
        throw const FakeError(
          429,
          'code_attempts',
          'Fallaste varias veces. Pide otro código.',
        );
      }
      if (call.text('code') != s.code) {
        s.wrong++;
        throw const FakeError(
          422,
          'code_wrong',
          'El código no coincide. Revísalo en tu correo.',
        );
      }
      s.doneAt = now;
      final who = s.done = person(
        fullName: s.fullName,
        email: s.email,
        password: s.password,
        phone: s.phone!,
        hasBusiness: s.business,
      );
      return FakeReply(201, who._signIn(device));
    });

    _route('POST', '/auth/sign-in', (call) {
      final email = call.text('email').toLowerCase();
      final device = _device(call);
      if ((_wrongPasswords[email] ?? 0) >= 5) {
        throw const FakeError(
          429,
          'too_many_attempts',
          'Fallaste varias veces. Espera 15 minutos o recupera tu contraseña.',
          wait: 900,
        );
      }
      final who = people.where((p) => p.email == email).firstOrNull;
      if (who == null || who.password != call.text('password')) {
        _wrongPasswords[email] = (_wrongPasswords[email] ?? 0) + 1;
        throw const FakeError(
          401,
          'bad_credentials',
          'El correo o la contraseña no coinciden.',
        );
      }
      _wrongPasswords.remove(email);
      return FakeReply(200, who._signIn(device));
    });

    _route('POST', '/auth/refresh', (call) {
      final token = call.text('refreshToken');
      for (final p in people) {
        for (final s in p.sessions) {
          final found = s._refresh[token];
          if (found == null) continue;
          return FakeReply(200, s._renew(found));
        }
      }
      throw _sessionClosed;
    });

    _route('POST', '/auth/sign-out', (call) {
      final token = call.text('refreshToken');
      for (final p in people) {
        for (final s in p.sessions) {
          // Si ya volvió a entrar en ese teléfono, la nueva sigue.
          if (s._refresh.containsKey(token)) s.closed = true;
        }
      }
      return const FakeReply(204);
    });

    _route('POST', '/auth/password/forgot', (call) {
      final email = call.text('email').toLowerCase();
      if (people.any((p) => p.email == email)) {
        mail.add((to: email, what: 'contraseña', secret: newUuid()));
      }
      return const FakeReply(202);
    });
  }

  static const _alreadyCreated = FakeError(
    409,
    'email_taken',
    'Tu cuenta ya quedó creada. Entra con tu correo y tu contraseña.',
  );

  _SignUp _signUp(FakeCall call) {
    final s = _signUps[call.params['id']];
    if (s == null || !now.isBefore(s.expires)) {
      throw const FakeError(
        410,
        'sign_up_expired',
        'Tu registro venció. Empieza de nuevo.',
      );
    }
    return s;
  }

  Json _device(FakeCall call) {
    final device = call.body['device'];
    if (device is! Json) throw invalid('device');
    final fine =
        RegExp(r'^[0-9a-f-]{36}$').hasMatch('${device['installationId']}') &&
        const {'android', 'ios'}.contains(device['platform']) &&
        '${device['name'] ?? ''}'.isNotEmpty &&
        device['isTablet'] is bool &&
        device['appVersion'] is String;
    if (!fine) throw invalid('device');
    return device;
  }

  // ------------------------------------------------------------- La persona

  void _personRoutes() {
    _route('GET', '/changes', (call) {
      final person = _signed(call).person;
      return FakeReply(
        200,
        person._since(call.query['after'], int.parse(call.query['limit']!)),
      );
    });

    on('PATCH', '/me', (turn) {
      final user = turn.person.only('user');
      if (turn.body['phone'] case final String phone
          when !RegExp(r'^3\d{9}$').hasMatch(phone)) {
        throw invalid('phone');
      }
      turn.put('user', {
        ...user,
        for (final k in const ['fullName', 'phone', 'hasBusiness'])
          if (turn.body[k] != null) k: turn.body[k],
      });
      return null;
    });

    on('PATCH', '/me/settings', (turn) {
      turn.put('settings', {
        ...turn.person.only('settings'),
        for (final k in const ['noticesOff', 'taxDocument'])
          if (turn.body.containsKey(k)) k: turn.body[k],
      });
      return null;
    });

    on('POST', '/answers', (turn) {
      final kind = turn.one('kind', const ['notice', 'recurring', 'deposit']);
      for (final key in (turn.body['add']! as List).cast<String>()) {
        turn.put('answers', {
          'id': '$kind:$key',
          'kind': kind,
          'key': key,
          'at': iso(now),
        });
      }
      for (final key in (turn.body['remove']! as List).cast<String>()) {
        turn.remove('answers', '$kind:$key');
      }
      return null;
    });

    _route('GET', '/me/devices', (call) {
      final me = _signed(call);
      return FakeReply(200, [
        for (final s in me.person.sessions)
          if (!s.closed)
            {
              'id': s.id,
              'name': s.device['name'],
              'isTablet': s.device['isTablet'],
              'current': s == me,
              'lastSeenAt': iso(s.lastSeen),
            },
      ]);
    });

    _route('POST', '/me/devices/close-others', (call) {
      final me = _signed(call);
      var closed = 0;
      for (final s in me.person.sessions) {
        if (s == me || s.closed) continue;
        s.closed = true;
        closed++;
      }
      return FakeReply(200, {'closed': closed});
    });

    _route('DELETE', '/me', (call) {
      // Repetirlo cuando ya no queda nada responde lo mismo.
      if (_gone.contains(call.token)) return const FakeReply(204);
      final me = _signed(call);
      for (final s in me.person.sessions) {
        _gone.addAll(s._access);
      }
      people.remove(me.person);
      return const FakeReply(204);
    });
  }

  final _gone = <String>{};

  // ---------------------------------------------------------------- La plata

  void _moneyRoutes() {
    on('POST', '/accounts', (turn) {
      final body = turn.body;
      final currency = body['currency'] as String? ?? 'COP';
      if (currency != 'COP' && body['rate'] is! num) {
        throw const FakeError(
          400,
          'rate_required',
          'Falta a cuánto estaba esa moneda.',
        );
      }
      final kind = turn.one('kind', _accountKinds);
      final card = kind == 'credit_card';
      final id = turn.person._addAccount(
        _Account(
          newUuid(),
          order: turn.order(),
          institutionId: body['institutionId'] as String?,
          institution: turn.text('name'),
          nickname: body['nickname'] as String?,
          kind: kind,
          last4: body['last4'] as String? ?? '',
          ownership: turn.one('ownership', _ownerships),
          currency: currency,
          rate: currency == 'COP' ? 1 : body['rate']! as num,
          keptBy: body['keptBy'] as String? ?? 'person',
          balance: turn.whole('balance'),
          at: now,
          creditLimit: card ? body['creditLimit'] as int? : null,
          statement: card ? body['statementBalance'] as int? : null,
          minimum: card ? body['minimumPayment'] as int? : null,
          paymentDue: card ? body['paymentDue'] as String? : null,
          interestRate: card ? body['interestRate'] as num? : null,
        ),
      );
      return {'createdId': id};
    });

    on('PATCH', '/accounts/:id', (turn) {
      final a = turn.person._account(turn.params['id']!);
      final body = turn.body;
      a
        ..institution = body['name'] as String? ?? a.institution
        ..last4 = body['last4'] as String? ?? a.last4;
      if (body.containsKey('nickname')) {
        a.nickname = body['nickname'] as String?;
      }
      if (body['ownership'] != null) {
        final from = a.ownership;
        a.ownership = turn.one('ownership', _ownerships);
        for (final id in (body['movements'] as List?) ?? const <Object?>[]) {
          final m = turn.person._movements[id];
          if (m == null || m.deleted || m.json['ownership'] != from) continue;
          m.json['ownership'] = a.ownership;
          turn.person._show(m);
        }
      }
      turn.person._showAccount(a);
      return null;
    });

    on('PUT', '/accounts/:id/balance', (turn) {
      final a = turn.person._account(turn.params['id']!);
      final newCut =
          turn.body['statementBalance'] != null ||
          turn.body['minimumPayment'] != null;
      a
        ..balance = turn.whole('balance')
        ..at = now
        ..anchor += 1;
      if (newCut) {
        a
          ..statement = turn.body['statementBalance'] as int?
          ..minimum = turn.body['minimumPayment'] as int?
          ..paymentDue = turn.body['paymentDue'] as String? ?? a.paymentDue
          ..cut += 1;
      }
      turn.person._showAccount(a);
      return null;
    });

    on('DELETE', '/accounts/:id', (turn) {
      final id = turn.params['id']!;
      if (turn.person._accounts[id]?.removed ?? true) return null;
      turn.person._accounts[id]!.removed = true;
      turn.remove('accounts', id);
      return null;
    });

    on('POST', '/transactions', (turn) {
      final person = turn.person;
      final id = turn.text('id');
      final known = person._movements[id];
      if (known != null) {
        if (known.deleted) {
          throw const FakeError(
            409,
            'movement_deleted',
            'Ese movimiento ya se había eliminado.',
          );
        }
        person._show(known);
        return {'alreadyDone': true};
      }
      final at = turn.instant('date');
      final kind = turn.one('kind', _movementKinds);
      final twins = [
        for (final m in person._movements.values)
          if (!m.deleted &&
              m.json['source'] == 'notice' &&
              m.json['accountId'] == turn.body['accountId'] &&
              m.json['amount'] == turn.body['amount'] &&
              m.json['kind'] == kind &&
              m.at.difference(at).inHours.abs() < 24)
            m.id,
      ];
      if (twins.isNotEmpty &&
          kind != 'transfer' &&
          turn.body['anyway'] != true) {
        throw FakeError(
          409,
          'movement_exists',
          'Ya tienes un movimiento igual. ¿Es el mismo?',
          details: {'candidates': twins},
        );
      }
      person._write(
        _Movement(id, {
          'id': id,
          'title': turn.text('title'),
          'amount': turn.pesos('amount'),
          'kind': kind,
          'accountId': turn.text('accountId'),
          'counterpartId': turn.body['counterpartId'],
          'incoming': turn.body['incoming'] ?? false,
          'categoryId': turn.one('categoryId', _categories),
          'ownership': turn.one('ownership', _ownerships),
          'date': iso(at),
          'dayOnly': false,
          'needsReview': false,
          'note': turn.body['note'],
          'source': 'manual',
          'original': null,
          'invoiceId': null,
          'billId': null,
          'order': turn.order(),
        }),
      );
      return null;
    });

    void edit(FakeTurn turn, String id, Json set) {
      final m = turn.person._live(id);
      m.json.addAll({
        ...set,
        if (set['date'] case final String date) 'date': iso(readZoned(date)),
      });
      turn.person._write(m);
    }

    on('PATCH', '/transactions/:id', (turn) {
      edit(turn, turn.params['id']!, turn.body['set']! as Json);
      return null;
    });

    on('PATCH', '/transactions', (turn) {
      final items = (turn.body['items']! as List).cast<Json>();
      // Todos o ninguno.
      for (final i in items) {
        turn.person._live(i['id']! as String);
      }
      for (final i in items) {
        edit(turn, i['id']! as String, i['set']! as Json);
      }
      return null;
    });

    Json? remove(FakeTurn turn, List<String> ids) {
      final live = [
        for (final id in ids)
          if (turn.person._movements[id] case final m? when !m.deleted) m,
      ];
      for (final m in live) {
        m.deleted = true;
        turn.person._move(m);
        turn.remove('transactions', m.id);
      }
      return live.isEmpty ? {'alreadyDone': true} : null;
    }

    on(
      'DELETE',
      '/transactions/:id',
      (turn) => remove(turn, [turn.params['id']!]),
    );
    on(
      'POST',
      '/transactions/delete',
      (turn) => remove(turn, (turn.body['ids']! as List).cast<String>()),
    );

    on('POST', '/transactions/:id/restore', (turn) {
      final m = turn.person._movements[turn.params['id']!];
      if (m == null) throw _movementGone;
      m.deleted = false;
      turn.person
        .._move(m)
        .._show(m);
      return null;
    });
  }

  static const _movementGone = FakeError(
    404,
    'movement_gone',
    'Ese movimiento ya no está.',
  );
  static const _accountGone = FakeError(
    404,
    'account_gone',
    'Esa cuenta ya no está en Inti.',
  );
  static const _accountKinds = [
    'savings',
    'checking',
    'wallet',
    'cash',
    'credit_card',
  ];
  static const _movementKinds = ['expense', 'income', 'transfer'];
  static const _ownerships = ['personal', 'business'];
  static const _categories = [
    'mercado',
    'transporte',
    'salidas',
    'salud',
    'hogar',
    'software',
    'honorarios',
    'entre-personas',
    'suscripciones',
    'otros',
    'traslado',
  ];
}

/// Cómo falla un pedido.
enum Fault {
  /// No hubo conexión: no salió del teléfono.
  offline,

  /// Llegó y se hizo, pero la conexión se cortó antes de responder.
  lost,

  /// Llegó y se hizo, pero la respuesta no llega nunca.
  silent,

  /// 503: está ocupado, y no hizo nada.
  busy,

  /// 429: son muchos seguidos, y no hizo nada.
  tooMany,

  /// Respondió el portal de un wifi, no Inti.
  portal,

  /// El error que se le diga (ver `FakeServer.fail`).
  refused,
}

/// Un pedido, como llegó.
class FakeCall {
  FakeCall(this.method, this.path, this.query, this._body, this.headers);

  final String method;

  /// Sin el `/v1`.
  final String path;
  final Map<String, String> query;
  final Object? _body;
  final Map<String, String> headers;

  /// Las partes con nombre de la ruta.
  final params = <String, String>{};

  Json get body => _body as Json? ?? const {};

  /// La llave del envío.
  String? get key => headers['idempotency-key'];

  String? get token => headers['authorization']?.replaceFirst('Bearer ', '');

  // Lo que lee, exigente como el de verdad.

  String text(String name) => switch (body[name]) {
    final String s when s.trim().isNotEmpty => s.trim(),
    _ => throw invalid(name),
  };

  bool flag(String name) => switch (body[name]) {
    final bool b => b,
    _ => throw invalid(name),
  };

  int whole(String name) => switch (body[name]) {
    final int n => n,
    _ => throw invalid(name),
  };

  int pesos(String name) => switch (body[name]) {
    final int n when n >= 1 && n <= 1000000000000 => n,
    _ => throw invalid(name),
  };

  String one(String name, List<String> values) => switch (body[name]) {
    final String s when values.contains(s) => s,
    _ => throw invalid(name),
  };

  @override
  String toString() => '$method $path';
}

class FakeReply {
  const FakeReply(this.status, [this.json, this.headers = const {}]);

  final int status;
  final Object? json;
  final Map<String, String> headers;
}

/// Un error del servidor, como lo define el contrato.
class FakeError implements Exception {
  const FakeError(
    this.status,
    this.code,
    this.message, {
    this.details,
    this.wait,
  });

  final int status;
  final String code;
  final String message;
  final Json? details;

  /// Los segundos de `Retry-After`.
  final int? wait;
}

FakeError invalid(String field) => FakeError(
  400,
  'invalid_input',
  'Hay datos que no se entienden. Actualiza Inti y vuelve a intentarlo.',
  details: {
    'fields': [field],
  },
);

/// Un instante, que siempre lleva su zona: sin ella no se sabe qué día fue.
DateTime readZoned(Object? value) {
  final zoned = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d.*(Z|[+-]\d\d:\d\d)$');
  if (!zoned.hasMatch('$value')) throw invalid('instante');
  return DateTime.parse('$value').toUtc();
}

String iso(DateTime instant) => instant.toUtc().toIso8601String();

/// Lo que se escribe de una persona de una sola vez.
class FakeTurn {
  FakeTurn._(this.person);

  final FakePerson person;
  late FakeCall _call;
  final _touched = <(String, String)>{};

  /// Lo que vuelve a deberse: `{'invoices': [ids]}`.
  final reopened = <String, List<String>>{};

  Json get body => _call.body;
  Map<String, String> get params => _call.params;
  String text(String name) => _call.text(name);
  int whole(String name) => _call.whole(name);
  int pesos(String name) => _call.pesos(name);
  String one(String name, List<String> values) => _call.one(name, values);
  DateTime instant(String name) => readZoned(body[name]);

  /// El número que ordena lo que se crea.
  int order() => ++person._order;

  void put(String list, Json item) => person.put(list, item);
  void remove(String list, String id) => person.remove(list, id);
}

/// Una persona en el servidor. Lo que se escribe aquí es como si lo hiciera
/// otro teléfono, o un aviso del banco.
class FakePerson {
  FakePerson._(this.server, {required this.email, required this.password});

  final FakeServer server;
  final String id = newUuid();
  final String email;
  String password;
  final sessions = <FakeSession>[];

  final _lists = <String, Map<String, Json>>{};
  final _changed = <(String, String), int>{};
  final _operations =
      <String, ({String what, List<(String, String)> refs, Json result})>{};
  final _accounts = <String, _Account>{};
  final _movements = <String, _Movement>{};
  int _seq = 0;
  int _order = 0;
  FakeTurn? _turn;

  /// Lo que hay en una lista.
  List<Json> list(String name) => [...?_lists[name]?.values];

  Json? find(String list, String id) => _lists[list]?[id];

  Json only(String list) => _lists[list]!['me']!;

  /// Pone algo en una lista. Fuera de un turno, es un cambio por su cuenta.
  void put(String list, Json item) => _change((turn) {
    final ref = _single.contains(list) ? 'me' : item['id']! as String;
    (_lists[list] ??= {})[ref] = {...item};
    turn._touched.add((list, ref));
  });

  void remove(String list, String id) => _change((turn) {
    _lists[list]?.remove(id);
    turn._touched.add((list, id));
  });

  /// Varios cambios en uno solo. Devuelve qué tocó.
  List<(String, String)> turn(void Function(FakeTurn turn) work) {
    final turn = _turn = FakeTurn._(this);
    try {
      work(turn);
    } finally {
      _turn = null;
    }
    if (turn._touched.isNotEmpty) {
      _seq++;
      for (final ref in turn._touched) {
        _changed[ref] = _seq;
      }
    }
    return [...turn._touched];
  }

  void _change(void Function(FakeTurn turn) work) {
    final current = _turn;
    current == null ? turn(work) : work(current);
  }

  static const _single = {'user', 'settings', 'capture'};

  Json _package(List<(String, String)> refs) => refs.length > 1000
      ? {'seq': _seq, 'more': true}
      : {'seq': _seq, ..._collect(refs)};

  Json _collect(Iterable<(String, String)> refs, {bool removed = true}) {
    final lists = <String, List<Json>>{};
    final gone = <String, List<String>>{};
    for (final (list, ref) in refs) {
      final item = _lists[list]?[ref];
      if (item != null) {
        (lists[list] ??= []).add(item);
      } else if (removed) {
        (gone[list] ??= []).add(ref);
      }
    }
    return {...lists, if (gone.isNotEmpty) 'removed': gone};
  }

  Json _since(String? cursor, int limit) {
    var from = (0, '', '');
    var reset = false;
    if (cursor != null) {
      final List<Object?> parts;
      try {
        parts = jsonDecode(utf8.decode(base64Url.decode(cursor))) as List;
      } on FormatException {
        throw const FakeError(
          400,
          'bad_cursor',
          'No se entiende desde dónde continuar.',
        );
      }
      final [epoch, seq as int, list as String, ref as String] = parts;
      reset = epoch != server._epoch || seq > _seq;
      if (!reset) from = (seq, list, ref);
    }
    int compare((int, String, String) a, (int, String, String) b) {
      final (n, list, ref) = a;
      final (n2, list2, ref2) = b;
      return n != n2
          ? n - n2
          : list != list2
          ? list.compareTo(list2)
          : ref.compareTo(ref2);
    }

    final rows = [
      for (final MapEntry(key: (list, ref), value: seq) in _changed.entries)
        if (compare((seq, list, ref), from) > 0) (seq, list, ref),
    ]..sort(compare);
    final page = rows.take(limit).toList();
    final last = page.lastOrNull ?? from;
    return {
      'seq': _seq,
      ..._collect([
        for (final (_, list, ref) in page) (list, ref),
      ], removed: from.$1 > 0),
      'cursor': base64Url.encode(
        utf8.encode(jsonEncode([server._epoch, last.$1, last.$2, last.$3])),
      ),
      'more': rows.length > limit,
      if (reset) 'reset': true,
    };
  }

  // ----------------------------------------------------------------- Sesiones

  /// Abre una sesión y devuelve lo que respondería el servidor. Cada teléfono
  /// tiene una sola.
  Json _signIn(Json device) {
    for (final p in server.people) {
      for (final s in p.sessions) {
        if (s.device['installationId'] == device['installationId']) {
          s.closed = true;
        }
      }
    }
    final session = FakeSession._(this, device);
    sessions.add(session);
    return {...session._pair(null), 'user': only('user')};
  }

  /// Una sesión en otro teléfono, o la que ya tenía uno abierta.
  Json openSession({String? installationId, String name = 'iPad'}) => _signIn({
    'installationId': installationId ?? newUuid(),
    'platform': name.startsWith('iP') ? 'ios' : 'android',
    'name': name,
    'isTablet': name == 'iPad',
    'appVersion': '0.1.0',
  });

  /// «Cerrar sesión en los demás», desde otro teléfono.
  void closeSessions() {
    for (final s in sessions) {
      s.closed = true;
    }
  }

  // ----------------------------------------------------------------- La plata

  /// Una cuenta. Devuelve su id.
  String account({
    String name = 'Nequi',
    String? institutionId = 'nequi',
    String kind = 'wallet',
    int balance = 850000,
    String last4 = '',
    String ownership = 'personal',
    String keptBy = 'person',
    int? statementBalance,
    int? minimumPayment,
    int? creditLimit,
    String? paymentDue,
  }) => _addAccount(
    _Account(
      newUuid(),
      order: ++_order,
      institutionId: institutionId,
      institution: name,
      kind: kind,
      last4: last4,
      ownership: ownership,
      keptBy: keptBy,
      balance: balance,
      at: server.now,
      statement: statementBalance,
      minimum: minimumPayment,
      creditLimit: creditLimit,
      paymentDue: paymentDue,
    ),
  );

  /// Un movimiento, como el que trae un aviso del banco. Devuelve su id.
  String movement(
    String accountId,
    int amount, {
    String? id,
    String title = 'Éxito Chapinero',
    String kind = 'expense',
    String categoryId = 'mercado',
    String ownership = 'personal',
    String source = 'notice',
    String? counterpartId,
    bool incoming = false,
    bool needsReview = false,
    bool dayOnly = false,
    DateTime? at,
  }) {
    final m = _Movement(id ?? 'aviso-${newUuid()}', {
      'title': title,
      'amount': amount,
      'kind': kind,
      'accountId': accountId,
      'counterpartId': counterpartId,
      'incoming': incoming,
      'categoryId': categoryId,
      'ownership': ownership,
      'date': iso(at ?? server.now),
      'dayOnly': dayOnly,
      'needsReview': needsReview,
      'note': null,
      'source': source,
      'original': null,
      'invoiceId': null,
      'billId': null,
      'order': ++_order,
    });
    m.json['id'] = m.id;
    _change((_) => _write(m));
    return m.id;
  }

  int balanceOf(String accountId) =>
      find('accounts', accountId)!['balance']! as int;

  String _addAccount(_Account a) {
    _accounts[a.id] = a;
    _showAccount(a);
    return a.id;
  }

  _Account _account(String id) {
    final a = _accounts[id];
    if (a == null || a.removed) throw FakeServer._accountGone;
    return a;
  }

  _Movement _live(String id) {
    final m = _movements[id];
    if (m == null || m.deleted) throw FakeServer._movementGone;
    return m;
  }

  void _write(_Movement m) {
    final j = m.json;
    // Un traslado y su categoría van juntos.
    if (j['kind'] == 'transfer') {
      j['categoryId'] = 'traslado';
    } else {
      j['counterpartId'] = null;
      j['incoming'] = false;
      if (j['categoryId'] == 'traslado') j['categoryId'] = 'otros';
    }
    if (j['counterpartId'] == j['accountId']) {
      throw const FakeError(
        400,
        'same_account',
        'Un traslado va de una cuenta a otra distinta.',
      );
    }
    final amount = j['amount']! as int;
    final comesIn =
        j['kind'] == 'income' || (j['kind'] == 'transfer' && m.incoming);
    final delta = comesIn ? amount : -amount;
    final before = {for (final e in m.effects) e.accountId: e};
    m.effects = [
      for (final (id, change, own) in [
        (j['accountId']! as String, delta, true),
        if (j['counterpartId'] case final String other) (other, -delta, false),
      ])
        if (before[id] case final prior?)
          _Effect(id, change, prior.anchor, prior.cut)
        else if (_account(id) case final a
            // Lo de un extracto ya venía en el saldo que dijo la persona.
            when !(a.keptBy == 'person' && own && j['source'] == 'imported'))
          _Effect(id, change, a.anchor, a.cut),
    ];
    _movements[m.id] = m;
    _move(m, also: before.keys);
    _show(m);
  }

  void _show(_Movement m) => put('transactions', m.json);

  /// Vuelve a sacar los saldos de las cuentas que toca [m].
  void _move(_Movement m, {Iterable<String> also = const []}) {
    for (final id in {...m.effects.map((e) => e.accountId), ...also}) {
      final a = _accounts[id];
      if (a != null && !a.removed) _showAccount(a);
    }
  }

  void _showAccount(_Account a) {
    var moved = 0;
    var paid = 0;
    for (final m in _movements.values) {
      if (m.deleted) continue;
      for (final e in m.effects) {
        if (e.accountId != a.id) continue;
        if (e.anchor == a.anchor) moved += e.delta;
        if (e.cut == a.cut && e.delta > 0) paid += e.delta;
      }
    }
    final card = a.kind == 'credit_card';
    final balance = card ? a.balance - moved : a.balance + moved;
    int? left(int? asked) =>
        !card || asked == null ? null : math.max(0, asked - paid);
    put('accounts', {
      'id': a.id,
      'institutionId': a.institutionId,
      'institution': a.institution,
      'badge': _badges[a.institutionId],
      'nickname': a.nickname,
      'kind': a.kind,
      'last4': a.last4,
      'ownership': a.ownership,
      'currency': a.currency,
      'rate': a.rate,
      'balance': balance,
      'keptBy': a.keptBy,
      'status': a.keptBy == 'person' ? 'manual' : 'connected',
      'lastSync': iso(a.at),
      'balanceSaidAt': iso(a.at),
      'creditLimit': a.creditLimit,
      'statementBalance': switch (left(a.statement)) {
        final int n => math.min(n, math.max(0, balance)),
        _ => null,
      },
      'minimumPayment': left(a.minimum),
      'askedMinimum': a.minimum,
      'paymentDue': a.paymentDue,
      'interestRate': a.interestRate,
      'order': a.order,
    });
  }

  static const _badges = {
    'nequi': 'NQ',
    'bancolombia': 'BC',
    'davivienda': 'DV',
    'daviplata': 'DP',
    'nu': 'NU',
  };
}

/// Una sesión abierta en un teléfono.
class FakeSession {
  FakeSession._(this.person, this.device) : lastSeen = person.server.now;

  final FakePerson person;
  final Json device;
  final String id = newUuid();
  DateTime lastSeen;
  bool closed = false;
  final _access = <String>{};
  final _refresh = <String, _Refresh>{};

  Json _pair(_Refresh? parent) {
    final access = 'acceso-${newUuid()}';
    final refresh = _Refresh('renovar-${newUuid()}', parent);
    parent?.children.add(refresh);
    _access.add(access);
    _refresh[refresh.token] = refresh;
    return {
      'accessToken': access,
      'refreshToken': refresh.token,
      'expiresIn': 900,
    };
  }

  /// Con el mismo se puede repetir mientras no se haya usado el que lo
  /// reemplazó. Si aparecen los dos en uso, alguien lo copió.
  Json _renew(_Refresh token) {
    if (closed) throw FakeServer._sessionClosed;
    final copied =
        token.voided || token.used && token.children.any((c) => c.used);
    if (copied) {
      closed = true;
      throw FakeServer._sessionClosed;
    }
    if (!token.used) {
      token.used = true;
      for (final sibling in token.parent?.children ?? const <_Refresh>[]) {
        if (sibling != token) sibling.voided = true;
      }
    }
    lastSeen = person.server.now;
    return _pair(token);
  }
}

class _Refresh {
  _Refresh(this.token, this.parent);

  final String token;
  final _Refresh? parent;
  final children = <_Refresh>[];
  bool used = false;
  bool voided = false;
}

class _SignUp {
  _SignUp(
    this.fullName,
    this.email,
    this.password, {
    required this.business,
    required this.expires,
  });

  final String fullName;
  final String email;
  final String password;
  final bool business;
  final DateTime expires;
  String? phone;
  String? code;
  DateTime? sentAt;
  int wrong = 0;
  FakePerson? done;
  DateTime? doneAt;
}

class _Account {
  _Account(
    this.id, {
    required this.order,
    required this.institutionId,
    required this.institution,
    required this.kind,
    required this.last4,
    required this.ownership,
    required this.keptBy,
    required this.balance,
    required this.at,
    this.nickname,
    this.currency = 'COP',
    this.rate = 1,
    this.creditLimit,
    this.statement,
    this.minimum,
    this.paymentDue,
    this.interestRate,
  });

  final String id;
  final int order;
  final String? institutionId;
  String institution;
  String? nickname;
  final String kind;
  String last4;
  String ownership;
  final String currency;
  final num rate;
  final String keptBy;

  /// El último saldo que dijo alguien. El de hoy sale de sumarle lo que pasó
  /// desde entonces.
  int balance;
  DateTime at;
  final int? creditLimit;
  int? statement;
  int? minimum;
  String? paymentDue;
  final num? interestRate;
  bool removed = false;

  /// Cambian con cada saldo y cada corte nuevo: lo de antes deja de contar.
  int anchor = 0;
  int cut = 0;
}

class _Movement {
  _Movement(this.id, this.json);

  final String id;
  final Json json;
  bool deleted = false;
  List<_Effect> effects = const [];

  bool get incoming => json['incoming'] == true;

  DateTime get at => DateTime.parse(json['date']! as String);
}

class _Effect {
  const _Effect(this.accountId, this.delta, this.anchor, this.cut);

  final String accountId;
  final int delta;
  final int anchor;
  final int cut;
}

class _Route {
  const _Route(this.method, this.pattern, this.names, this.work);

  final String method;
  final RegExp pattern;
  final List<String> names;
  final FakeReply Function(FakeCall call) work;
}

class _Fault {
  _Fault(this.fault, this.left, this.on, [this.error]);

  final Fault fault;
  final String on;
  final FakeError? error;
  int left;
}

/// La red entre la app y el servidor: aquí pasan las fallas.
class _Wire extends http.BaseClient {
  _Wire(this.server);

  final FakeServer server;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    final stop = switch (request) {
      http.Abortable(:final abortTrigger) => abortTrigger,
      _ => null,
    };
    final call = FakeCall(
      request.method,
      request.url.path.replaceFirst('/v1', ''),
      request.url.queryParameters,
      bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes)),
      request.headers,
    );
    final found = _faultFor(call);
    final fault = found?.fault;
    if (server.offline || fault == Fault.offline) {
      throw const SocketException("Failed host lookup: 'api.inti.app'");
    }
    if (fault == Fault.portal) {
      return _reply(request, 200, utf8.encode('<html>Acepta para seguir'));
    }
    server.calls.add(call);
    final reply = switch (fault) {
      Fault.busy => const FakeReply(
        503,
        {'code': 'try_again', 'message': 'Inti está ocupada.'},
        {'retry-after': '1'},
      ),
      Fault.tooMany => const FakeReply(
        429,
        {'code': 'too_many', 'message': 'Son muchos intentos seguidos.'},
        {'retry-after': '60'},
      ),
      _ => server._handle(call, found?.error),
    };
    if (fault == Fault.lost) {
      throw http.ClientException(
        'Connection closed before full header was received',
        request.url,
      );
    }
    if (fault == Fault.silent || server.delay > Duration.zero) {
      final wait = Completer<void>();
      final timer = fault == Fault.silent
          ? null
          : Timer(server.delay, wait.complete);
      var cancelled = false;
      await Future.any([
        wait.future,
        if (stop != null) stop.then((_) => cancelled = true),
      ]);
      timer?.cancel();
      if (cancelled) throw http.RequestAbortedException(request.url);
    }
    return _reply(
      request,
      reply.status,
      reply.json == null ? const [] : utf8.encode(jsonEncode(reply.json)),
      reply.headers,
    );
  }

  _Fault? _faultFor(FakeCall call) {
    for (final f in server._faults) {
      if (!'$call'.startsWith(f.on)) continue;
      if (--f.left == 0) server._faults.remove(f);
      return f;
    }
    return null;
  }

  static http.StreamedResponse _reply(
    http.BaseRequest request,
    int status,
    List<int> body, [
    Map<String, String> headers = const {},
  ]) => http.StreamedResponse(
    Stream.value(body),
    status,
    request: request,
    headers: headers,
  );
}
