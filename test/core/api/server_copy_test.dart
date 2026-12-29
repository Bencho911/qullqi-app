import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/async/combine.dart';

import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

void main() {
  late FakeServer server;
  late FakePerson ana;
  late String nequi;
  late MemoryCopyStore store;
  late ApiClient api;
  late ServerCopy copy;

  /// La app de Ana, apenas abierta.
  Future<void> openApp() async {
    api = ApiClient(
      base: Uri.parse('https://api.inti.app'),
      http: server.client,
      storage: MemoryVault(),
    );
    await api.openSession(ana.openSession());
    copy = ServerCopy(api, store);
  }

  void check(String what, Future<void> Function(WidgetTester t) body) =>
      testWidgets(what, (t) async {
        server = FakeServer();
        ana = server.person();
        nequi = ana.account();
        store = MemoryCopyStore();
        await openApp();
        await body(t);
      });

  /// Lo que va mostrando una lista: los títulos, o «falla».
  List<Object> seen(ServerList list, {String field = 'title'}) {
    final out = <Object>[];
    final sub = copy
        .watch(list, (j) => j[field]!)
        .listen(out.add, onError: (_) => out.add('falla'));
    addTearDown(sub.cancel);
    return out;
  }

  Future<void> start(WidgetTester t) async {
    await copy.open(ana.id);
    unawaited(copy.refresh());
    await t.pump();
  }

  /// Pide que se actualice y espera, aunque falle.
  Future<void> refresh(WidgetTester t) async {
    copy.refresh().ignore();
    await t.pump(const Duration(seconds: 4));
  }

  group('La primera descarga', () {
    check('no muestra nada hasta tener todas las páginas', (t) async {
      for (var i = 0; i < 2500; i++) {
        ana.movement(nequi, 1000 + i, id: 'aviso-$i', title: '$i');
      }
      server.delay = const Duration(seconds: 1);
      final titles = seen(ServerList.transactions);
      final balances = seen(ServerList.accounts, field: 'balance');
      await copy.open(ana.id);
      copy.refresh().ignore();
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(server.callsTo('GET /changes'), hasLength(3));
      expect(titles, isEmpty);
      expect(balances, isEmpty);
      expect(copy.whole, isFalse);
      await t.pump(const Duration(seconds: 1));
      expect(titles.single, hasLength(2500));
      expect(balances.single, [ana.balanceOf(nequi)]);
    });

    check('si se corta a la mitad, sigue donde iba', (t) async {
      for (var i = 0; i < 2500; i++) {
        ana.movement(nequi, 1000, id: 'aviso-$i', title: '$i');
      }
      final titles = seen(ServerList.transactions);
      await copy.open(ana.id);
      copy.refresh().ignore();
      // Llegan dos páginas y se cae la red.
      unawaited(
        Future.doWhile(() async {
          await Future<void>.value();
          return server.callsTo('GET /changes').length < 2;
        }).then((_) => server.offline = true),
      );
      await t.pump(const Duration(seconds: 5));
      expect(titles, ['falla']);
      expect(copy.whole, isFalse);
      server
        ..offline = false
        ..calls.clear();
      await refresh(t);
      expect(server.callsTo('GET /changes'), hasLength(1));
      expect(titles.last, hasLength(2500));
    });

    check('quien acaba de crear su cuenta ve listas vacías, no una falla', (
      t,
    ) async {
      final goals = seen(ServerList.goals);
      await start(t);
      expect(goals, [isEmpty]);
    });

    check('sin nadie adentro no pide ni muestra nada', (t) async {
      final accounts = seen(ServerList.accounts, field: 'id');
      await copy.refresh();
      await t.pump(const Duration(seconds: 1));
      expect(server.calls, isEmpty);
      expect(accounts, isEmpty);
      await start(t);
      expect(accounts, [
        [nequi],
      ]);
    });
  });

  group('Un cambio', () {
    check('muestra todo lo que cambió en el mismo momento', (t) async {
      await start(t);
      // Lo que se ve de cada lista cada vez que cualquiera avisa.
      final moments = <(int, int)>[];
      var movements = 0;
      var balance = 0;
      final subs = [
        copy.watch(ServerList.transactions, (j) => j).listen((all) {
          movements = all.length;
        }),
        copy.watch(ServerList.accounts, (j) => j).listen((all) {
          balance = all.single['balance']! as int;
          // Al avisar la segunda lista, la primera ya está al día, y al leer
          // cualquiera directamente, también.
          moments.add((
            copy.all(ServerList.transactions, (j) => j).length,
            balance,
          ));
        }),
      ];
      await t.pump();
      await copy.change(
        'POST',
        '/transactions',
        body: {
          'id': 'm-1',
          'kind': 'expense',
          'amount': 50000,
          'accountId': nequi,
          'categoryId': 'mercado',
          'ownership': 'personal',
          'title': 'Éxito',
          'date': '2026-10-24T19:00:00.000Z',
        },
      );
      // Sin esperar nada: al terminar, ya está a la vista.
      expect((movements, balance), (1, 800000));
      expect(moments, [(0, 850000), (1, 800000)]);
      for (final s in subs) {
        unawaited(s.cancel());
      }
    });

    check('deja a la vista lo que creó, para abrir su detalle', (t) async {
      await start(t);
      final result = await copy.change(
        'POST',
        '/accounts',
        body: {
          'name': 'Efectivo',
          'kind': 'cash',
          'ownership': 'personal',
          'balance': 20000,
        },
      );
      final id = result['createdId']! as String;
      expect(copy.find(ServerList.accounts, id)!['institution'], 'Efectivo');
    });

    check('si no se sabe si quedó, mira y muestra la verdad', (t) async {
      final balances = seen(ServerList.accounts, field: 'balance');
      await start(t);
      server.next(Fault.silent, times: 2, on: 'DELETE');
      final asked = expectLater(
        copy.change('DELETE', '/accounts/$nequi'),
        throwsA(isA<TimeoutException>()),
      );
      await t.pump(const Duration(seconds: 21));
      await t.pump(const Duration(seconds: 21));
      await asked;
      await t.pump();
      expect(balances.last, isEmpty);
    });

    check('si ya no está, actualiza lo que se veía', (t) async {
      final movement = ana.movement(nequi, 1000);
      final titles = seen(ServerList.transactions);
      await start(t);
      // Lo borró en otro teléfono.
      ana.remove('transactions', movement);
      server.on('PATCH', '/transactions/:id', (_) {
        throw const FakeError(404, 'movement_gone', 'Ya no está.');
      });
      await expectLater(
        copy.change(
          'PATCH',
          '/transactions/$movement',
          body: {'set': const <String, Object?>{}},
        ),
        throwsA(isA<ApiException>()),
      );
      await t.pump();
      expect(titles.last, isEmpty);
    });

    check('si cambió tanto que no cabe, baja los cambios', (t) async {
      server.on('POST', '/imports', (turn) {
        for (var i = 0; i < 1500; i++) {
          turn.person.movement(nequi, 1000, id: 'x-1-$i', source: 'imported');
        }
        return null;
      });
      final titles = seen(ServerList.transactions);
      await start(t);
      await copy.change('POST', '/imports', body: {'id': '1'});
      expect(titles.last, hasLength(1500));
    });
  });

  group('Lo que llega en desorden', () {
    Json package(int seq, {int? balance, bool gone = false}) => {
      'seq': seq,
      if (balance != null)
        'accounts': [
          {...ana.find('accounts', nequi)!, 'balance': balance},
        ],
      if (gone)
        'removed': {
          'accounts': [nequi],
        },
      'result': const <String, Object?>{},
    };

    /// Responde con lo que se le diga, en el orden en que se le pida.
    void replies(Map<String, Json> all) {
      for (final MapEntry(key: path, value: json) in all.entries) {
        server.raw('POST', path, json);
      }
    }

    check('una respuesta vieja no pisa una nueva', (t) async {
      final balances = seen(ServerList.accounts, field: 'balance');
      await start(t);
      replies({
        '/new': package(50, balance: 300000),
        '/old': package(49, balance: 700000),
      });
      await copy.change('POST', '/new');
      await copy.change('POST', '/old');
      expect(balances.last, [300000]);
      expect(balances, hasLength(2));
    });

    check('ni revive lo que ya se borró', (t) async {
      final ids = seen(ServerList.accounts, field: 'id');
      await start(t);
      replies({
        '/gone': package(50, gone: true),
        '/old': package(49, balance: 700000),
      });
      await copy.change('POST', '/gone');
      await copy.change('POST', '/old');
      expect(ids.last, isEmpty);
    });

    check('un cambio hecho mientras baja la lista no se pierde', (t) async {
      final balances = seen(ServerList.accounts, field: 'balance');
      await start(t);
      // La lista sale antes y llega después que la respuesta del cambio.
      server.delay = const Duration(seconds: 3);
      ana.movement(nequi, 1000);
      copy.refresh().ignore();
      await t.pump();
      server.delay = Duration.zero;
      replies({'/new': package(50, balance: 1)});
      await copy.change('POST', '/new');
      expect(balances.last, [1]);
      await t.pump(const Duration(seconds: 3));
      expect(balances.last, [1]);
    });
  });

  group('Actualizar', () {
    check('trae solo lo que cambió, también lo borrado', (t) async {
      final a = ana.movement(nequi, 1000, title: 'A');
      ana.movement(nequi, 2000, title: 'B');
      final titles = seen(ServerList.transactions);
      await start(t);
      ana
        ..movement(nequi, 3000, title: 'C')
        ..remove('transactions', a);
      server.calls.clear();
      await refresh(t);
      expect(titles.last, ['B', 'C']);
      expect(server.callsTo('GET /changes').single.query, contains('after'));
    });

    check('si no cambió nada, nadie se entera', (t) async {
      final titles = seen(ServerList.transactions);
      await start(t);
      await refresh(t);
      expect(titles, hasLength(1));
    });

    check('veinte a la vez piden una sola; y una más si algo pudo cambiar', (
      t,
    ) async {
      await start(t);
      server
        ..calls.clear()
        ..delay = const Duration(seconds: 1);
      final titles = seen(ServerList.transactions);
      for (var i = 0; i < 20; i++) {
        copy.refresh().ignore();
      }
      await t.pump(const Duration(milliseconds: 500));
      // Llegó un aviso cuando la primera ya había salido.
      ana.movement(nequi, 1000, title: 'Tarde');
      copy.refresh().ignore();
      await t.pump(const Duration(seconds: 3));
      expect(server.callsTo('GET /changes'), hasLength(2));
      expect(titles.last, ['Tarde']);
    });

    check('si se restauró una copia de la base, empieza de nuevo', (t) async {
      for (var i = 0; i < 9; i++) {
        ana.movement(nequi, 1000, id: 'aviso-$i', title: '$i');
      }
      final titles = seen(ServerList.transactions);
      await start(t);
      // Los últimos nunca pasaron, y los turnos vuelven atrás.
      for (var i = 5; i < 9; i++) {
        ana.remove('transactions', 'aviso-$i');
      }
      server.restoreBackup();
      await refresh(t);
      expect(titles.last, ['0', '1', '2', '3', '4']);
      // Lo que sigue se recibe bien aunque el turno sea menor que el de antes.
      await copy.change('DELETE', '/transactions/aviso-0');
      expect(titles.last, ['1', '2', '3', '4']);
    });

    check('si el servidor ya no entiende desde dónde seguir, baja todo', (
      t,
    ) async {
      ana.movement(nequi, 1000, title: 'A');
      await start(t);
      await t.pump();
      store.saved = {...store.saved!, 'cursor': 'eso-no-es'};
      await openApp();
      final titles = seen(ServerList.transactions);
      await start(t);
      expect(titles.last, ['A']);
      expect(
        server.callsTo('GET /changes').last.query,
        isNot(contains('after')),
      );
    });

    check('lo que no conoce no tumba la lista', (t) async {
      ana
        ..put('puntos', {'id': 'p-1', 'valor': 5})
        ..movement(nequi, 1000, title: 'A')
        ..movement(nequi, 1000, title: 'B');
      final amounts = <List<int>>[];
      final sub = copy
          .watch(
            ServerList.transactions,
            (j) => j['title'] == 'A' ? throw Exception('raro') : 1,
          )
          .listen(amounts.add);
      await start(t);
      expect(amounts.last, [1]);
      unawaited(sub.cancel());
      // Lo de una versión más nueva se guarda para cuando se actualice la app.
      await t.pump();
      expect((store.saved!['lists']! as Json).keys, contains('puntos'));
    });
  });

  group('Sin internet', () {
    /// Una pantalla que muestra una lista: cómo la ve, y cómo la vuelve a
    /// pedir.
    ({AsyncValue<List<Object>> Function() now, void Function() retry}) screen(
      ServerList list, {
      Duration? Function(int, Object)? retry,
    }) {
      final provider = StreamProvider<List<Object>>(
        (ref) => copy.watch(list, (j) => (j['title'] ?? j['id'])!),
      );
      final app = ProviderContainer(retry: retry ?? (_, _) => null);
      addTearDown(app.dispose);
      app.listen(provider, (_, _) {});
      return (
        now: () => app.read(provider),
        retry: () => app.invalidate(provider),
      );
    }

    check('muestra lo último que guardó, y después dice que no pudo', (
      t,
    ) async {
      ana.movement(nequi, 1000, title: 'A');
      await start(t);
      await t.pump();
      // Otro día, sin red.
      server.offline = true;
      await openApp();
      final titles = seen(ServerList.transactions);
      await copy.open(ana.id);
      copy.refresh().ignore();
      await t.pump();
      expect(titles, [
        ['A'],
      ]);
      await t.pump(const Duration(seconds: 4));
      expect(titles, [
        ['A'],
        'falla',
      ]);
      // Vuelve la red: se actualiza, aunque no haya cambiado nada.
      server.offline = false;
      await refresh(t);
      expect(titles.last, ['A']);
    });

    check('una pantalla que se abre sin red ve lo guardado, con su aviso', (
      t,
    ) async {
      await start(t);
      server.offline = true;
      await refresh(t);
      final goals = screen(ServerList.goals);
      await t.pump();
      expect(goals.now().value, isEmpty);
      expect(anyStale([goals.now()]), isTrue);
      expect(goals.now().isLoading, isFalse);
      await t.pump(const Duration(seconds: 4));
    });

    check('reintentar espera cómo sale, y lo dice', (t) async {
      ana.movement(nequi, 1000, title: 'A');
      final movements = screen(ServerList.transactions);
      await start(t);
      server.offline = true;
      await refresh(t);
      expect(movements.now().hasError, isTrue);
      movements.retry();
      // Mientras tanto se sigue viendo lo anterior, y que se está pidiendo.
      expect(movements.now().isLoading, isTrue);
      expect(movements.now().hasError, isTrue);
      expect(movements.now().value, ['A']);
      await t.pump(const Duration(seconds: 4));
      expect(movements.now().isLoading, isFalse);
      expect(anyStale([movements.now()]), isTrue);
      server.offline = false;
      movements.retry();
      expect(movements.now().isLoading, isTrue);
      await t.pump(const Duration(seconds: 1));
      expect(movements.now().upToDate, ['A']);
    });

    check('se vuelve a intentar solo un par de veces', (t) async {
      await start(t);
      screen(ServerList.transactions, retry: retryPolicy);
      screen(ServerList.accounts, retry: retryPolicy);
      server
        ..calls.clear()
        ..next(Fault.busy, times: 999);
      copy.refresh().ignore();
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      // Tres veces, con tres intentos cada una.
      expect(server.callsTo('GET /changes'), hasLength(9));
    });

    check('a quien no está mirando se le muestra una sola vez, al volver', (
      t,
    ) async {
      final titles = <Object>[];
      final sub = copy
          .watch(ServerList.transactions, (j) => j['title']!)
          .listen(titles.add, onError: (_) => titles.add('falla'));
      await start(t);
      titles.clear();
      sub.pause();
      for (final title in ['A', 'B', 'C']) {
        ana.movement(nequi, 1000, title: title);
        await refresh(t);
      }
      server.offline = true;
      await refresh(t);
      expect(titles, isEmpty);
      sub.resume();
      await t.pump();
      expect(titles, [
        ['A', 'B', 'C'],
        'falla',
      ]);
      unawaited(sub.cancel());
    });
  });

  group('De quién es', () {
    late FakePerson luis;

    check('al entrar otra persona no queda nada de la primera', (t) async {
      ana.movement(nequi, 1000, title: 'Secreto');
      await start(t);
      await t.pump();
      luis = server.person(email: 'luis@correo.co');
      await copy.forget();
      expect(store.saved, isNull);
      await api.openSession(luis.openSession());
      final titles = seen(ServerList.transactions);
      await copy.open(luis.id);
      await copy.refresh();
      expect(titles, [isEmpty]);
      expect(copy.only(ServerList.user)!['id'], luis.id);
    });

    check('la copia de otra persona en el teléfono no se usa', (t) async {
      ana.movement(nequi, 1000, title: 'Secreto');
      await start(t);
      await t.pump();
      luis = server.person(email: 'luis@correo.co');
      await openApp();
      await copy.open(luis.id);
      expect(copy.whole, isFalse);
      expect(store.saved, isNull);
    });

    check('lo que venía en camino para la primera se descarta', (t) async {
      ana.movement(nequi, 1000, title: 'Secreto');
      server.delay = const Duration(seconds: 5);
      await copy.open(ana.id);
      copy.refresh().ignore();
      final change = copy.change('DELETE', '/accounts/$nequi');
      await t.pump(const Duration(seconds: 1));
      luis = server.person(email: 'luis@correo.co');
      await copy.forget();
      await api.openSession(luis.openSession());
      await copy.open(luis.id);
      server.delay = Duration.zero;
      final titles = seen(ServerList.transactions);
      await copy.refresh();
      await t.pump(const Duration(seconds: 10));
      await change;
      expect(titles, [isEmpty]);
      expect(copy.only(ServerList.user)!['id'], luis.id);
      expect(store.saved!['owner'], luis.id);
    });
  });
}
