import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart' show slowAfter;
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// Una pantalla del inventario: a dónde ir y qué hacer antes de mirarla.
class AppScreen {
  const AppScreen(
    this.name,
    this.route, {
    this.extra,
    this.signedIn = true,
    this.lock = false,
    this.scope,
    this.overrides = const [],
    this.settle = true,
    this.act,
  });

  /// Un número y un nombre corto: "42-meta". Una hoja o un paso de una pantalla
  /// lleva su número con una letra: "42b-meta-eliminar".
  final String name;
  final String route;
  final Object? extra;
  final bool signedIn;
  final bool lock;
  final String? scope;
  final List<Override> overrides;

  /// `false` cuando hay una animación que no termina (cargas).
  final bool settle;

  /// Lo que hay que tocar para llegar: abrir una hoja, pasar al segundo paso.
  final Future<void> Function(WidgetTester tester)? act;
}

/// Toca lo que encuentra [f], después de llevarlo a la vista. Falla si no
/// responde: así una hoja que no se abrió no pasa por revisada.
Future<void> tapOn(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  expect(f.hitTestable(), findsWidgets, reason: 'no se puede tocar: $f');
  await tester.tap(f.hitTestable().first);
  await tester.pumpAndSettle();
}

/// Deja pasar lo que una carga normal: la pantalla dice que está tardando.
Future<void> waitTooLong(WidgetTester tester) async {
  await tester.pump(slowAfter);
  await tester.pumpAndSettle();
}

/// Las cuentas en un estado fijo: ninguna, fallando o cargando.
Override accountsAre(Stream<List<Account>> Function() stream) =>
    accountsRepositoryProvider.overrideWith((_) => _FakeAccounts(stream()));

class _FakeAccounts implements AccountsRepository {
  _FakeAccounts(this.stream);

  final Stream<List<Account>> stream;

  @override
  Stream<List<Account>> watch() => stream;

  @override
  Future<void> sync() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
