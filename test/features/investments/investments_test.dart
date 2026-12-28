import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart'
    show ConnectionFailure;
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/rates.dart';
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart'
    show connectTimeout;
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/domain/investment_source.dart';
import 'package:inti/features/investments/presentation/widgets/rate_field.dart';
import 'package:inti/features/networth/presentation/widgets/step_chart.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const _tall = Size(390, 1700);

/// Abre la app y va directo a [route] (las pantallas de Inversiones viven
/// encima de las pestañas).
Future<ProviderContainer> openRoute(
  WidgetTester tester,
  String route, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Size size = _tall,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    textScale: textScale,
    size: size,
    prefs: prefs,
    overrides: overrides,
  );
  // Se apila encima del Inicio, como en la app: "atrás" tiene a dónde volver.
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
  return container;
}

/// Repositorio que cuenta lo que se le pide y puede demorarse o fallar.
class _Fund extends MockInvestmentsRepository {
  _Fund() : super(now: () => testNow, latency: Duration.zero);

  final List<String> calls = [];
  Completer<void>? hold;
  bool fail = false;

  Future<void> _answer(String call) async {
    calls.add(call);
    await hold?.future;
    if (fail) throw Exception('sin respuesta');
  }

  @override
  Future<void> sync() async {
    await _answer('sync');
    return await super.sync();
  }

  @override
  Future<List<Investment>> connect(
    InvestmentSource source, {
    Ownership ownership = Ownership.personal,
    String? requestId,
  }) async {
    await _answer('connect ${source.id} ${ownership.name}');
    return await super.connect(
      source,
      ownership: ownership,
      requestId: requestId,
    );
  }

  @override
  Future<void> update(Investment investment) async {
    await _answer('update ${investment.id}');
    return await super.update(investment);
  }

  @override
  Future<Investment> addManual({
    required String name,
    required InvestmentKind kind,
    required int invested,
    required int value,
    required Ownership ownership,
    String? institution,
    DateTime? maturity,
    double? annualRate,
    String? requestId,
  }) async {
    await _answer('add $name');
    return await super.addManual(
      requestId: requestId,
      name: name,
      kind: kind,
      invested: invested,
      value: value,
      ownership: ownership,
      institution: institution,
      maturity: maturity,
      annualRate: annualRate,
    );
  }

  @override
  Future<void> remove(String id) async {
    await _answer('remove $id');
    return await super.remove(id);
  }
}

/// Lista fija de inversiones.
class _Fixed implements InvestmentsRepository {
  const _Fixed(this.items);

  final List<Investment> items;

  @override
  Stream<List<Investment>> watch() => Stream.value(items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BrokenGoals implements PlansRepository {
  @override
  Stream<List<Budget>> watchBudgets() => Stream.value(const []);

  @override
  Stream<List<Goal>> watchGoals() => Stream.error(Exception('sin conexión'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Trae la lista una vez, y la siguiente actualización falla.
class _Stale extends MockInvestmentsRepository {
  _Stale() : super(now: () => testNow, latency: Duration.zero);

  @override
  Stream<List<Investment>> watch() {
    final out = StreamController<List<Investment>>();
    out.onCancel = super.watch().listen((value) {
      out
        ..add(value)
        ..addError(Exception('sin respuesta'));
    }).cancel;
    return out.stream;
  }
}

/// Lo que el lector dice solo, sin que nadie toque: las regiones vivas.
List<String> _spoken(WidgetTester tester) {
  final out = <String>[];
  void visit(SemanticsNode n) {
    final d = n.getSemanticsData();
    if (d.flagsCollection.isLiveRegion && !n.isMergedIntoParent) {
      out.add(d.label);
    }
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

/// Un CDT a mano que vence [maturity], con lo demás igual.
_Fund _withCdt(DateTime? maturity) {
  final fund = _Fund();
  unawaited(
    fund.addManual(
      name: 'CDT Coopcentral',
      kind: InvestmentKind.cdt,
      institution: 'Coopcentral',
      invested: 5000000,
      value: 5120000,
      ownership: Ownership.personal,
      maturity: maturity,
      annualRate: 0.105,
    ),
  );
  fund.calls.clear();
  return fund;
}

Investment _cdtOf(ProviderContainer c) => c
    .read(investmentsProvider)
    .requireValue
    .firstWhere((i) => i.id == 'manual-0');

Override _fund(InvestmentsRepository repo) =>
    investmentsRepositoryProvider.overrideWith((_) => repo);

Investment _investment(
  String id, {
  InvestmentKind kind = InvestmentKind.crypto,
  DateTime? maturity,
  ConnectionStatus status = ConnectionStatus.manual,
}) => Investment(
  id: id,
  name: 'Inversión $id',
  kind: kind,
  ownership: Ownership.personal,
  invested: 1000000,
  value: 1100000,
  openedOn: DateTime(2026, 4, 24),
  status: status,
  lastSync: testNow,
  maturity: maturity,
);

Future<void> typeAmount(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.bySemanticsLabel(d).last);
    await tester.pump();
  }
}

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Cálculos', () {
    late List<Investment> all;
    setUpAll(() async {
      all = await MockInvestmentsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
    });

    Investment byId(String id) => all.firstWhere((i) => i.id == id);

    test('el portafolio suma valor, lo puesto y la ganancia', () {
      final p = Portfolio.of(all);
      expect(p.value, 16593800);
      expect(p.invested, 16000000);
      expect(p.gain, 593800);
      expect(signedPercent(p.returnRatio), '+3,7 %');
    });

    test('el reparto va de mayor a menor', () {
      final p = Portfolio.of(all);
      expect(p.byKind.map((s) => s.kind).toList(), [
        InvestmentKind.cdt,
        InvestmentKind.pension,
        InvestmentKind.stock,
        InvestmentKind.fund,
        InvestmentKind.crypto,
      ]);
      expect(p.byKind.first.value, 8207500);
      expect(p.byKind.fold<double>(0, (s, k) => s + k.ratio), closeTo(1, 1e-9));
    });

    test('solo lo personal', () {
      final p = Portfolio.of(
        all.where((i) => i.ownership == Ownership.personal),
      );
      expect(p.value, 11473800);
      expect(signedPercent(p.returnRatio), '+4,3 %');
    });

    test('una pérdida y una ganancia por inversión', () {
      final loss = byId('acciones-trii');
      expect(loss.gain, -126000);
      expect(signedPercent(loss.returnRatio), '−6,3 %');
      expect(signedPercent(byId('cripto-bitcoin').returnRatio), '+28,0 %');
      expect(signedPercent(0), '0,0 %');
    });

    test('las tasas se dicen "al año", sin decimales de más', () {
      expect(perYear(0.098), '9,8 % al año');
      expect(perYear(0.27), '27 % al año');
      expect(perYear(0.08), '8 % al año');
    });

    test('el mismo día, unos meses después', () {
      expect(inMonths(DateTime(2026, 10, 24), 3), DateTime(2027, 1, 24));
      // Febrero es más corto: su último día.
      expect(inMonths(DateTime(2026, 11, 30), 3), DateTime(2027, 2, 28));
    });

    test('la tasa se escribe y se lee igual', () {
      for (final (text, rate) in [
        ('9,8', 0.098),
        ('10', 0.1),
        ('8,25', 0.0825),
        ('100', 1.0),
      ]) {
        expect(rateFrom(text), closeTo(rate, 1e-9), reason: text);
        expect(rateText(rate), text);
      }
      expect(rateText(null), isEmpty);
      expect(rateError(''), isNull);
      expect(rateError('980'), isNotNull);
    });

    group('al renovar un CDT', () {
      final before = Investment(
        id: 'c',
        name: 'CDT',
        kind: InvestmentKind.cdt,
        ownership: Ownership.personal,
        invested: 5000000,
        value: 5120000,
        openedOn: DateTime(2026, 4, 21),
        maturity: DateTime(2026, 10, 21),
        annualRate: 0.105,
        status: ConnectionStatus.manual,
        lastSync: DateTime(2026, 10, 14),
      );
      Investment renew(int value, {int added = 0, double? rate = 0.09}) =>
          before.renewed(
            until: DateTime(2027, 4, 21),
            value: value,
            added: added,
            annualRate: rate,
            now: now,
          );

      test('el plazo nuevo empieza donde acabó el anterior', () {
        final after = renew(5262000);
        expect(after.openedOn, DateTime(2026, 10, 21));
        expect(after.maturity, DateTime(2027, 4, 21));
        expect(after.annualRate, 0.09);
        expect(after.lastSync, now);
        expect(renew(5262000, rate: null).annualRate, isNull);
      });

      test('con todo adentro, lo ganado sigue contando', () {
        expect(renew(5262000).invested, 5000000);
        expect(renew(5262000).gain, 262000);
      });

      test('la plata nueva no es ganancia', () {
        final after = renew(8262000, added: 3000000);
        expect(after.invested, 8000000);
        expect(after.gain, 262000);
      });

      test('sacar una parte no es una pérdida', () {
        expect(renew(5000000).gain, 0);
        expect(renew(3000000).invested, 3000000);
        expect(renew(3000000).gain, 0);
        // Sacó lo ganado y puso más: solo queda lo que es suyo.
        final after = renew(6000000, added: 2000000);
        expect(after.invested, 6000000);
        expect(after.gain, 0);
      });
    });

    test('días para el vencimiento', () {
      expect(byId('cdt-confiar').daysToMaturity(now), 6);
      expect(byId('cdt-bancolombia').daysToMaturity(now), 60);
      expect(byId('cripto-bitcoin').daysToMaturity(now), isNull);
    });

    test('proyección sin y con rendimiento', () {
      final plain = projectGrowth(
        initial: 0,
        monthly: 100000,
        months: 12,
        annualRate: 0,
      );
      expect(plain.finalValue, 1200000);
      expect(plain.earned, 0);
      final grown = projectGrowth(
        initial: 1000000,
        monthly: 0,
        months: 12,
        annualRate: 0.10,
      );
      expect(grown.finalValue, 1100000);
      expect(grown.earned, 100000);
    });

    test('meses para llegar a una meta', () {
      expect(
        monthsToReach(
          target: 1200000,
          initial: 0,
          monthly: 100000,
          annualRate: 0,
        ),
        12,
      );
      expect(
        monthsToReach(target: 100, initial: 100, monthly: 0, annualRate: 0),
        0,
      );
      // Sin aportes ni rendimiento nunca llega.
      expect(
        monthsToReach(target: 1000, initial: 0, monthly: 0, annualRate: 0.1),
        isNull,
      );
    });

    test('el aporte mensual calculado alcanza la meta justo', () {
      final x = monthlyForTarget(
        target: 12000000,
        initial: 0,
        months: 24,
        annualRate: 0.10,
      );
      expect(
        projectGrowth(
          initial: 0,
          monthly: x,
          months: 24,
          annualRate: 0.10,
        ).finalValue,
        greaterThanOrEqualTo(12000000),
      );
      expect(
        projectGrowth(
          initial: 0,
          monthly: x - 1,
          months: 24,
          annualRate: 0.10,
        ).finalValue,
        lessThan(12000000),
      );
      expect(
        monthlyForTarget(
          target: 1200000,
          initial: 0,
          months: 12,
          annualRate: 0,
        ),
        100000,
      );
    });

    test('valor al final de cada año', () {
      expect(
        yearlyValues(initial: 0, monthly: 100000, years: 3, annualRate: 0),
        [1200000, 2400000, 3600000],
      );
    });
  });

  group('Repositorio', () {
    late MockInvestmentsRepository repo;
    setUp(
      () => repo = MockInvestmentsRepository(
        now: () => now,
        latency: Duration.zero,
      ),
    );

    test('conectar trae las inversiones de la entidad', () async {
      final created = await repo.connect(InvestmentSources.byId('davivienda')!);
      expect(created, hasLength(1));
      expect(created.single.kind, InvestmentKind.cdt);
      expect(created.single.status, ConnectionStatus.connected);
      expect(
        (await repo.watch().first).any((i) => i.id == created.single.id),
        isTrue,
      );
    });

    test('lo conectado queda en la parte que se eligió', () async {
      final created = await repo.connect(
        InvestmentSources.byId('davivienda')!,
        ownership: Ownership.business,
      );
      expect(created.single.ownership, Ownership.business);
    });

    test('una entidad que no responde da un error explicable', () {
      expect(
        () => repo.connect(InvestmentSources.byId('porvenir')!),
        throwsA(isA<ConnectionFailure>()),
      );
      expect(
        () => repo.connect(InvestmentSources.byId('skandia')!),
        throwsA(isA<ConnectionFailure>()),
      );
    });

    test('agregar a mano parte del valor que pusiste', () async {
      final i = await repo.addManual(
        name: ' Mi CDT ',
        kind: InvestmentKind.cdt,
        invested: 1000000,
        value: 1000000,
        ownership: Ownership.personal,
      );
      expect(i.name, 'Mi CDT');
      expect(i.isManual, isTrue);
      expect(i.institution, isNull);
    });

    test('actualizar el valor y quitar', () async {
      await repo.updateValue('cripto-bitcoin', 700000);
      var items = await repo.watch().first;
      expect(items.firstWhere((i) => i.id == 'cripto-bitcoin').value, 700000);
      await repo.remove('cripto-bitcoin');
      items = await repo.watch().first;
      expect(items.any((i) => i.id == 'cripto-bitcoin'), isFalse);
    });

    test('repetir la misma solicitud no la trae dos veces', () async {
      final source = InvestmentSources.byId('bancolombia')!;
      final before = (await repo.watch().first).length;
      final first = await repo.connect(source, requestId: 'a');
      final again = await repo.connect(source, requestId: 'a');
      expect(again.map((i) => i.id), first.map((i) => i.id));
      expect(await repo.watch().first, hasLength(before + first.length));
    });

    test('reconectar deja la inversión al día', () async {
      await repo.reconnect('pension-proteccion');
      final p = (await repo.watch().first).firstWhere(
        (i) => i.id == 'pension-proteccion',
      );
      expect(p.status, ConnectionStatus.connected);
      expect(p.lastSync, now);
    });
  });

  group('Lista', () {
    testWidgets('cuánto valen, lo ganado una vez, cuáles son y en qué', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.investments);
      expect(find.text(r'$16.593.800'), findsOneWidget);
      expect(find.bySemanticsLabel('Pusiste: 16.000.000 pesos'), findsOne);
      expect(
        find.bySemanticsLabel('Ganaste el 3,7 %: 593.800 pesos'),
        findsOne,
      );
      expect(find.text(r'$593.800'), findsOneWidget);
      expect(find.text('CDT a 180 días'), findsOneWidget);
      expect(find.text('Bitcoin'), findsWidgets);
      expect(
        find.text('Venció el permiso. Valor del 22 de octubre'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^CDT, 8.207.500 pesos, 49')),
        findsOne,
      );
      // El CDT del negocio vence en 6 días: se destaca arriba.
      expect(find.text('CDT Confiar vence en 6 días'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('cada una dice cuánto ha rendido, para compararlas', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.investments);
      expect(find.text(r'+$87.500 (2,9 %)'), findsOneWidget);
      expect(find.text(r'−$126.000 (6,3 %)'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp('^Acciones y ETF.*Perdiste 126.000 pesos, el 6,3 %'),
        ),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('al cambiar de vista, el lector dice cuánto valen', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await openRoute(tester, Routes.investments);
      expect(_spoken(tester), isEmpty);
      unawaited(container.read(scopeProvider.notifier).select(Scope.business));
      await tester.pumpAndSettle();
      expect(_spoken(tester), ['Tus inversiones valen: 5.120.000 pesos']);
      handle.dispose();
    });

    testWidgets('si no se pudo actualizar, lo dice y deja reintentar', (
      tester,
    ) async {
      for (final route in [
        Routes.investments,
        Routes.investment('cdt-bancolombia'),
      ]) {
        await openRoute(tester, route, overrides: [_fund(_Stale())]);
        expect(
          find.text('No pudimos actualizar tus inversiones'),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsOneWidget);
      }
    });

    testWidgets('la vista Personal deja fuera lo del negocio', (tester) async {
      await openRoute(tester, Routes.investments, prefs: {'scope': 'personal'});
      expect(find.text('CDT Confiar'), findsNothing);
      expect(find.text(r'$11.473.800'), findsOneWidget);
    });

    testWidgets('sin ninguna, dice qué se gana y cómo empezar', (tester) async {
      await openRoute(
        tester,
        Routes.investments,
        overrides: [_fund(const _Fixed([]))],
      );
      expect(find.text('Suma lo que tienes invertido'), findsOneWidget);
      expect(find.text('Conectar un banco o fondo'), findsOneWidget);
    });

    testWidgets('ninguna en esta parte ofrece ver la otra', (tester) async {
      await openRoute(
        tester,
        Routes.investments,
        prefs: {'scope': 'business'},
        overrides: [
          _fund(_Fixed([_investment('a'), _investment('b')])),
        ],
      );
      expect(find.text('No tienes inversiones en Negocio'), findsOneWidget);
      expect(find.text('Las 2 que tienes están en Personal.'), findsOneWidget);
      await tapText(tester, 'Ver Personal');
      expect(find.text('Inversión a'), findsOneWidget);
    });

    testWidgets('actualizar dice cuántas y cuál falta; si falla, también', (
      tester,
    ) async {
      final fund = _Fund();
      await openRoute(
        tester,
        Routes.investments,
        size: phone,
        overrides: [_fund(fund)],
      );
      Future<void> pull() async {
        await tester.fling(
          find.text('Tus inversiones valen'),
          const Offset(0, 400),
          1200,
        );
        await tester.pumpAndSettle();
      }

      await pull();
      expect(
        find.text('Actualizamos 3 de 4 inversiones. Falta Protección.'),
        findsOneWidget,
      );
      fund.fail = true;
      await pull();
      expect(find.textContaining('No pudimos actualizar'), findsOneWidget);
      expect(find.text(r'$16.593.800'), findsOneWidget);
    });

    testWidgets('desde Cuentas se llega a las inversiones', (tester) async {
      final container = await pumpApp(tester, size: const Size(390, 1900));
      container.read(routerProvider).go(Routes.accounts);
      await tester.pumpAndSettle();
      await tapText(tester, '6 inversiones');
      expect(find.text('Tus inversiones valen'), findsOneWidget);
    });
  });

  group('Detalle', () {
    testWidgets('un CDT: ganancia, tasa y cuánto falta', (tester) async {
      await openRoute(tester, Routes.investment('cdt-bancolombia'));
      expect(find.text('CDT en Bancolombia'), findsOneWidget);
      expect(find.text('Ganaste el 2,9 %'), findsOneWidget);
      expect(find.text(r'$87.500'), findsOneWidget);
      expect(find.text('9,8 % al año'), findsOneWidget);
      expect(find.text('Vence en 60 días'), findsOneWidget);
      expect(find.text('Hoy: van 120 de 180 días.'), findsOneWidget);
      // Viene del banco: el valor no se edita a mano.
      expect(find.text('Actualizar valor'), findsNothing);
    });

    testWidgets('una pérdida se dice sin alarma', (tester) async {
      await openRoute(tester, Routes.investment('acciones-trii'));
      expect(find.text('Perdiste el 6,3 %'), findsOneWidget);
      expect(find.text(r'$126.000'), findsOneWidget);
      expect(find.textContaining('Puede valer menos'), findsOneWidget);
    });

    testWidgets('un CDT que ya venció pide mirar en el banco', (tester) async {
      await openRoute(
        tester,
        Routes.investment('a'),
        overrides: [
          _fund(
            _Fixed([
              _investment(
                'a',
                kind: InvestmentKind.cdt,
                maturity: DateTime(2026, 10, 21),
              ),
            ]),
          ),
        ],
      );
      expect(find.text('Venció hace 3 días'), findsOneWidget);
      expect(find.textContaining('Hoy: van'), findsNothing);
    });

    testWidgets('un CDT a mano ya vencido se renueva, y se puede deshacer', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.investment('manual-0'),
        overrides: [_fund(_withCdt(DateTime(2026, 10, 21)))],
      );
      expect(find.text('Venció hace 3 días'), findsOneWidget);
      await tapText(tester, 'Lo renové');
      // Sin decir hasta cuándo no se guarda.
      await tapText(tester, 'Guardar renovación');
      expect(find.text('Elige hasta cuándo va ahora.'), findsOneWidget);
      // El plazo corre desde que venció, no desde hoy.
      await tapText(tester, '6 meses más');
      expect(find.text('Vence el 21 de abril de 2027.'), findsOneWidget);
      await writeIn(tester, '¿Con cuánto se renovó?', '5262000');
      expect(
        find.text(r'Ganaste $262.000 desde que lo abriste.'),
        findsOneWidget,
      );
      await writeIn(
        tester,
        '¿Qué porcentaje te paga al año? (opcional)',
        '9,1',
      );
      await tapText(tester, 'Guardar renovación');
      expect(
        find.text(
          'Guardamos la renovación de CDT Coopcentral hasta el 21 de abril de '
          '2027',
        ),
        findsOneWidget,
      );
      expect(find.text('Vence en 179 días'), findsOneWidget);
      expect(find.text('9,1 % al año'), findsOneWidget);
      expect(find.text('Lo renové'), findsNothing);
      expect(_cdtOf(container).value, 5262000);
      expect(_cdtOf(container).gain, 262000);
      await tapText(tester, 'Deshacer');
      expect(find.text('Venció hace 3 días'), findsOneWidget);
      expect(_cdtOf(container).value, 5120000);
      expect(_cdtOf(container).annualRate, 0.105);
    });

    testWidgets('la plata nueva de una renovación no se cuenta como ganada', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.investment('manual-0'),
        overrides: [_fund(_withCdt(DateTime(2026, 10, 21)))],
      );
      await tapText(tester, 'Lo renové');
      await tapText(tester, '6 meses más');
      await writeIn(tester, '¿Con cuánto se renovó?', '8120000');
      await tapText(tester, 'Le puse plata nueva');
      await tapText(tester, 'Guardar renovación');
      expect(find.text('Escribe cuánta plata nueva pusiste.'), findsOneWidget);
      await writeIn(tester, '¿Cuánta plata nueva?', '3000000');
      expect(
        find.text(r'Ganaste $120.000 desde que lo abriste.'),
        findsOneWidget,
      );
      await tapText(tester, 'Guardar renovación');
      expect(_cdtOf(container).invested, 8000000);
      expect(_cdtOf(container).gain, 120000);
    });

    testWidgets('mientras guarda la renovación, el botón espera', (
      tester,
    ) async {
      final fund = _withCdt(DateTime(2026, 10, 21));
      await openRoute(
        tester,
        Routes.investment('manual-0'),
        overrides: [_fund(fund)],
      );
      await tapText(tester, 'Lo renové');
      await tapText(tester, '6 meses más');
      fund.hold = Completer<void>();
      // Dos toques antes de que alcance a mostrarse ocupado.
      await tester.tap(find.text('Guardar renovación'));
      await tester.tap(find.text('Guardar renovación'));
      await tester.pump();
      expect(find.text('Guardando…'), findsOneWidget);
      expect(find.text('Guardar renovación'), findsNothing);
      fund.hold!.complete();
      await tester.pumpAndSettle();
      expect(fund.calls, ['update manual-0']);
      expect(find.text('¿Cómo quedó CDT Coopcentral?'), findsNothing);
    });

    testWidgets('cerrar la renovación a medias pregunta', (tester) async {
      await openRoute(
        tester,
        Routes.investment('manual-0'),
        overrides: [_fund(_withCdt(DateTime(2026, 10, 21)))],
      );
      await tapText(tester, 'Lo renové');
      await tapText(tester, '6 meses más');
      await closeSheet(tester);
      expect(find.text('¿Descartar la renovación?'), findsOneWidget);
    });

    testWidgets('la fecha de un CDT a mano se corrige en el calendario', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.investment('manual-0'),
        overrides: [_fund(_withCdt(DateTime(2027, 4, 24)))],
      );
      // Todavía no vence: no hay nada que renovar.
      expect(find.text('Lo renové'), findsNothing);
      // De uno a mano no se sabe cuándo se abrió: no se da por empezado hoy.
      expect(
        find.text('Hoy: van 0 de 182 días desde el 24 de octubre.'),
        findsOneWidget,
      );
      await tapText(tester, 'Cambiar vencimiento');
      await tapText(tester, '15');
      await tapText(tester, 'Elegir fecha');
      expect(_cdtOf(container).maturity, DateTime(2027, 4, 15));
      expect(
        find.text('CDT Coopcentral vence el 15 de abril de 2027'),
        findsOneWidget,
      );
      // También después de salir.
      await goBack(tester);
      await tapText(tester, 'Deshacer');
      expect(find.text('CDT Coopcentral quedó como estaba'), findsOneWidget);
      expect(_cdtOf(container).maturity, DateTime(2027, 4, 24));
    });

    testWidgets('sin fecha, el detalle deja ponerla', (tester) async {
      final container = await openRoute(
        tester,
        Routes.investment('manual-0'),
        overrides: [_fund(_withCdt(null))],
      );
      expect(find.textContaining('Falta la fecha.'), findsOneWidget);
      await tapText(tester, 'Poner la fecha');
      // Se abre tres meses adelante: el plazo más común.
      await tapText(tester, '15');
      await tapText(tester, 'Elegir fecha');
      expect(_cdtOf(container).maturity, DateTime(2027, 1, 15));
      expect(find.text('Cambiar vencimiento'), findsOneWidget);
    });

    testWidgets('la de un CDT conectado la trae el banco', (tester) async {
      await openRoute(tester, Routes.investment('cdt-bancolombia'));
      expect(find.text('Cambiar vencimiento'), findsNothing);
      expect(find.text('Lo renové'), findsNothing);
    });

    testWidgets('reconectar una inversión con el permiso vencido', (
      tester,
    ) async {
      await openRoute(tester, Routes.investment('pension-proteccion'));
      expect(find.text('Venció el permiso de Protección'), findsOneWidget);
      // Igual de grave que en la lista.
      expect(
        tester
            .widget<InlineNotice>(
              find.widgetWithText(
                InlineNotice,
                'Venció el permiso de Protección',
              ),
            )
            .tone,
        MessageTone.danger,
      );
      await tapText(tester, 'Reconectar Protección');
      expect(find.text('Reconectamos Protección'), findsOneWidget);
      expect(find.text('Venció el permiso de Protección'), findsNothing);
    });

    testWidgets('actualizar el valor de una inversión a mano', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.investment('cripto-bitcoin'), size: phone);
      await tapText(tester, 'Actualizar valor');
      expect(find.text(r'El 21 de octubre valía $640.000.'), findsOneWidget);
      // En cero no se guarda, y se dice qué falta. El botón se llama igual que
      // la pantalla: es lo último que lo dice.
      await tapText(tester, 'Actualizar valor', index: 1);
      expect(find.text('Escribe cuánto vale hoy.'), findsOneWidget);
      await typeAmount(tester, '700000');
      expect(find.text('Con este valor ganas'), findsOneWidget);
      await tapText(tester, 'Actualizar valor', index: 1);
      expect(find.text('Actualizamos Bitcoin'), findsOneWidget);
      expect(find.text('Ganaste el 40,0 %'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('eliminar una inversión a mano pide confirmar', (tester) async {
      await openRoute(tester, Routes.investment('cripto-bitcoin'));
      await tapText(tester, 'Eliminar Bitcoin');
      expect(find.textContaining('Tu plata no se mueve'), findsOneWidget);
      await tester.tap(find.text('Eliminar Bitcoin').last);
      await tester.pumpAndSettle();
      expect(find.text('Eliminamos Bitcoin'), findsOneWidget);
    });

    testWidgets('si no se pudo quitar, lo dice y sigue ahí', (tester) async {
      final fund = _Fund()..fail = true;
      await openRoute(
        tester,
        Routes.investment('acciones-trii'),
        overrides: [_fund(fund)],
      );
      await tapText(tester, 'Quitar Acciones y ETF');
      await tester.tap(find.text('Quitar Acciones y ETF').last);
      await tester.pumpAndSettle();
      expect(
        find.text('No pudimos quitar Acciones y ETF. Sigue aquí.'),
        findsOneWidget,
      );
      expect(find.text(r'$1.874.000'), findsWidgets);
    });

    testWidgets('una inversión que ya no está', (tester) async {
      await openRoute(tester, Routes.investment('no-existe'));
      expect(find.text('Esta inversión ya no está en Inti'), findsOneWidget);
    });
  });

  group('Agregar y conectar', () {
    Future<void> accept(WidgetTester tester) async {
      await tester.ensureVisible(find.byType(CheckMark));
      await tester.tap(find.byType(CheckMark));
      await tester.pumpAndSettle();
    }

    testWidgets('agregar a mano valida y crea una sola vez', (tester) async {
      final fund = _Fund()..hold = Completer<void>();
      await openRoute(tester, Routes.addInvestment, overrides: [_fund(fund)]);
      await tapText(tester, 'Agregar inversión');
      expect(find.textContaining('Ponle un nombre'), findsOneWidget);
      expect(find.text('Escribe cuánto pusiste.'), findsOneWidget);
      await writeIn(tester, '¿Cómo la llamas?', 'Mi CDT');
      await writeIn(tester, '¿Cuánto pusiste?', '1000000');
      expect(find.text('1.000.000'), findsOneWidget);
      final button = tester.getCenter(find.text('Agregar inversión'));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pump();
      fund.hold!.complete();
      await tester.pumpAndSettle();
      expect(fund.calls, ['add Mi CDT']);
      expect(find.text('Agregamos Mi CDT'), findsOneWidget);
      expect(find.text('Valor de hace un momento'), findsOneWidget);
    });

    testWidgets('una tasa que no se entiende se explica', (tester) async {
      await openRoute(tester, Routes.addInvestment);
      await writeIn(tester, '¿Cómo la llamas?', 'Mi CDT');
      await writeIn(tester, '¿Cuánto pusiste?', '1000000');
      await writeIn(
        tester,
        '¿Qué porcentaje te paga al año? (opcional)',
        '980',
      );
      await tapText(tester, 'Agregar inversión');
      expect(find.textContaining('entre 0 y 100'), findsOneWidget);
    });

    testWidgets('el vencimiento se ve como fecha', (tester) async {
      await openRoute(tester, Routes.addInvestment);
      await tapText(tester, 'En 3 meses');
      expect(find.text('Vence el 24 de enero de 2027.'), findsOneWidget);
      // Cambiar solo eso ya cuenta como algo por guardar.
      await closeTask(tester);
      expect(find.text('¿Descartar esta inversión?'), findsOneWidget);
    });

    testWidgets('se puede poner la fecha exacta que dice el banco', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await openRoute(
        tester,
        Routes.addInvestment,
        overrides: [_fund(_Fund())],
      );
      await writeIn(tester, '¿Cómo la llamas?', 'Mi CDT');
      await writeIn(tester, '¿Cuánto pusiste?', '1000000');
      await tapText(tester, 'Otra fecha');
      await tapText(tester, '15');
      await tapText(tester, 'Elegir fecha');
      // El chip dice cuál, y el lector, que se puede cambiar.
      expect(
        find.bySemanticsLabel('15 de enero de 2027. Cambiar'),
        findsOneWidget,
      );
      await tapText(tester, 'Agregar inversión');
      expect(_cdtOf(container).maturity, DateTime(2027, 1, 15));
      handle.dispose();
    });

    testWidgets('el lector dice el título de cada paso al conectar', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.connectInvestment);
      expect(_spoken(tester), isEmpty);
      await tapText(tester, 'Porvenir');
      expect(_spoken(tester), ['Conectar Porvenir']);
      handle.dispose();
    });

    testWidgets('arrepentirse de agregarla a mano vuelve a la lista con la '
        'búsqueda', (tester) async {
      await openRoute(tester, Routes.connectInvestment);
      await tester.enterText(find.byType(TextField), 'Coopcentral');
      await tester.pumpAndSettle();
      await tapText(tester, 'Agregar «Coopcentral» a mano');
      expect(find.text('Inversión a mano'), findsWidgets);
      expect(find.widgetWithText(TextField, 'Coopcentral'), findsOneWidget);
      await closeTask(tester);
      expect(find.text('Inversión a mano'), findsNothing);
      expect(find.text('Conectar un banco o fondo'), findsWidgets);
      expect(find.widgetWithText(TextField, 'Coopcentral'), findsOneWidget);
    });

    testWidgets('al guardarla a mano se cierran las dos y se ve', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.connectInvestment);
      await tapText(tester, 'Skandia');
      await writeIn(tester, '¿Cómo la llamas?', 'Mi fondo');
      await writeIn(tester, '¿Cuánto pusiste?', '1000000');
      await tapText(tester, 'Agregar inversión');
      expect(find.text('Agregamos Mi fondo'), findsOneWidget);
      expect(find.text('Fondo de inversión en Skandia'), findsOneWidget);
      await goBack(tester);
      expect(find.text('Conectar un banco o fondo'), findsNothing);
      expect(container.read(routerProvider).state.uri.path, Routes.home);
    });

    testWidgets('si el banco no contesta, no encierra ni dice que falló', (
      tester,
    ) async {
      final fund = _Fund()..hold = Completer<void>();
      final container = await openRoute(
        tester,
        Routes.connectInvestment,
        overrides: [_fund(fund)],
      );
      await tapText(tester, 'Davivienda');
      await accept(tester);
      await tester.tap(find.text('Conectar Davivienda').last);
      await tester.pump();
      await tester.pump(connectTimeout);
      await tester.pumpAndSettle();
      expect(find.text('No sabemos si quedó conectada'), findsWidgets);
      expect(find.textContaining('No se guardó nada'), findsNothing);
      // Reintentar no la trae dos veces.
      final before = container.read(investmentsProvider).requireValue.length;
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      expect(find.text('Conectando con Davivienda'), findsOneWidget);
      fund.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos Davivienda'), findsWidgets);
      expect(
        container.read(investmentsProvider).requireValue,
        hasLength(before + 1),
      );
    });

    testWidgets('salir y conectarlo otra vez no lo trae dos veces', (
      tester,
    ) async {
      final fund = _Fund()..hold = Completer<void>();
      final container = await openRoute(
        tester,
        Routes.connectInvestment,
        overrides: [_fund(fund)],
      );
      final before = container.read(investmentsProvider).requireValue.length;
      Future<void> connect({bool business = false}) async {
        await tapText(tester, 'Davivienda');
        if (business) await tapText(tester, 'Negocio');
        await accept(tester);
        await tester.tap(find.text('Conectar Davivienda').last);
        await tester.pump();
      }

      await connect();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Ver tus inversiones');
      unawaited(
        container.read(routerProvider).push<void>(Routes.connectInvestment),
      );
      await tester.pumpAndSettle();
      await connect(business: true);
      fund.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos Davivienda'), findsWidgets);
      expect(fund.calls.where((c) => c.startsWith('connect')), hasLength(2));
      final now = container.read(investmentsProvider).requireValue;
      expect(now, hasLength(before + 1));
      // Vale lo último que respondió.
      expect(
        now.singleWhere((i) => i.institution == 'Davivienda').ownership,
        Ownership.business,
      );
    });

    testWidgets('el atrás del sistema responde mientras conecta', (
      tester,
    ) async {
      final fund = _Fund()..hold = Completer<void>();
      await openRoute(
        tester,
        Routes.connectInvestment,
        overrides: [_fund(fund)],
      );
      await tapText(tester, 'Davivienda');
      await accept(tester);
      await tester.tap(find.text('Conectar Davivienda').last);
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('No sabemos si quedó conectada'), findsWidgets);
      await tapText(tester, 'Ver tus inversiones');
      expect(find.text('No sabemos si quedó conectada'), findsNothing);
    });

    testWidgets('conectar un banco trae sus inversiones', (tester) async {
      await openRoute(tester, Routes.connectInvestment);
      // Lo que ya está conectado y lo que todavía no se puede, a la vista.
      expect(find.text('Ya conectado'), findsWidgets);
      expect(find.text('Todavía no se conectan'), findsOneWidget);
      await tapText(tester, 'Davivienda');
      expect(find.textContaining('comprar, vender'), findsOneWidget);
      // Sin autorización no se continúa.
      await tester.tap(find.text('Conectar Davivienda').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Marca la autorización para continuar.'),
        findsOneWidget,
      );
      await accept(tester);
      await tester.tap(find.text('Conectar Davivienda').last);
      await tester.pumpAndSettle();
      expect(find.text('Conectamos Davivienda'), findsWidgets);
      expect(
        find.text('Trajimos 1 inversión. Ya cuenta en tu patrimonio.'),
        findsOneWidget,
      );
    });

    testWidgets('desde Negocio, lo conectado queda en Negocio y una vez', (
      tester,
    ) async {
      final fund = _Fund()..hold = Completer<void>();
      await openRoute(
        tester,
        Routes.connectInvestment,
        prefs: {'scope': 'business'},
        overrides: [_fund(fund)],
      );
      await tapText(tester, 'Davivienda');
      await accept(tester);
      final button = tester.getCenter(find.text('Conectar Davivienda').last);
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pump();
      expect(fund.calls, ['connect davivienda business']);
      fund.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos Davivienda'), findsWidgets);
    });

    testWidgets('un banco que no responde ofrece reintentar o a mano', (
      tester,
    ) async {
      await openRoute(tester, Routes.connectInvestment);
      await tapText(tester, 'Porvenir');
      await accept(tester);
      await tester.tap(find.text('Conectar Porvenir').last);
      await tester.pumpAndSettle();
      expect(find.text('No pudimos conectar Porvenir'), findsWidgets);
      expect(find.text('Reintentar'), findsOneWidget);
      await tapText(tester, 'Agregarla a mano');
      expect(find.widgetWithText(TextField, 'Porvenir'), findsOneWidget);
    });
  });

  group('Simulador', () {
    testWidgets('muestra el resultado desde el inicio y mientras se ajusta', (
      tester,
    ) async {
      await openRoute(tester, Routes.simulator);
      Projection expected(int monthly, int years, double rate) => projectGrowth(
        initial: 0,
        monthly: monthly,
        months: years * 12,
        annualRate: rate,
      );
      var p = expected(100000, 5, 0.08);
      expect(find.text('En 5 años tendrías'), findsOneWidget);
      expect(find.text(Cop.format(p.finalValue)), findsWidgets);
      await writeIn(tester, '¿Cuánto pones cada mes?', '250000');
      await tapText(tester, '1 año');
      await tapText(tester, '12 % al año');
      p = expected(250000, 1, 0.12);
      expect(find.text('En 1 año tendrías'), findsOneWidget);
      expect(find.text(Cop.format(p.finalValue)), findsOneWidget);
      expect(find.text(Cop.format(p.contributed)), findsOneWidget);
      expect(find.text(Cop.format(p.earned)), findsOneWidget);
      // Siempre aclara que es un ejercicio.
      expect(find.text('Es un ejercicio, no una promesa'), findsOneWidget);
    });

    testWidgets('con el teclado abierto, el resultado sigue a la vista', (
      tester,
    ) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await openRoute(tester, Routes.simulator, size: const Size(360, 640));
      await tester.dragFrom(const Offset(180, 100), const Offset(0, -260));
      await tester.pumpAndSettle();
      await writeIn(tester, '¿Cuánto pones cada mes?', '250000');
      final p = projectGrowth(
        initial: 0,
        monthly: 250000,
        months: 60,
        annualRate: 0.08,
      );
      final result = find.text(Cop.format(p.finalValue)).hitTestable();
      expect(result, findsOneWidget);
      expect(tester.getBottomLeft(result).dy, lessThan(640 - 300));
    });

    testWidgets('el lector la llama por su nombre y no por la cifra', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.simulator, size: phone);
      String name() {
        final names = <String>[];
        void visit(SemanticsNode n) {
          final d = n.getSemanticsData();
          if (d.flagsCollection.namesRoute) names.add(d.label);
          n.visitChildren((c) {
            visit(c);
            return true;
          });
        }

        visit(
          tester
              .binding
              .renderViews
              .first
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!,
        );
        return names.last;
      }

      expect(name(), 'Simular una inversión');
      // Al bajar, la barra sí repite el resultado que quedó arriba.
      await tester.dragFrom(const Offset(195, 700), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(name(), startsWith('En 5 años, '));
      expect(name(), endsWith(' pesos'));
      await tester.dragFrom(const Offset(195, 300), const Offset(0, 900));
      await tester.pumpAndSettle();
      expect(name(), 'Simular una inversión');
      handle.dispose();
    });

    testWidgets('con el dedo se lee otro año', (tester) async {
      await openRoute(tester, Routes.simulator);
      final chart = tester.getRect(find.byType(StepChart));
      final gesture = await tester.startGesture(
        Offset(chart.left + 90, chart.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('En 1 año tendrías'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('En 5 años tendrías'), findsOneWidget);
    });

    testWidgets('con un teclado físico, las flechas leen otro año', (
      tester,
    ) async {
      await openRoute(tester, Routes.simulator);
      bool onChart() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<StepChart>() !=
          null;
      for (var i = 0; i < 20 && !onChart(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(onChart(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('En 4 años tendrías'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(find.text('En 5 años tendrías'), findsOneWidget);
    });

    testWidgets('el resultado se oye una sola vez, se escriba o se elija', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.simulator);
      await tapText(tester, '12 % al año');
      final p = projectGrowth(
        initial: 0,
        monthly: 100000,
        months: 60,
        annualRate: 0.12,
      );
      expect(_spoken(tester), [
        'En 5 años tendrías: ${Cop.spoken(p.finalValue)}',
      ]);
      // Con el teclado abierto lo dice la franja que está encima de él.
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await writeIn(tester, '¿Cuánto pones cada mes?', '250000');
      expect(_spoken(tester), [startsWith('En 5 años tendrías')]);
      handle.dispose();
    });

    testWidgets('con una meta compara llegar guardando o invirtiendo', (
      tester,
    ) async {
      await openRoute(tester, Routes.simulatorForGoal('g-emergencia'));
      expect(find.text('Tu meta: Fondo de emergencia'), findsOneWidget);
      expect(find.text('Guardando, sin invertir'), findsOneWidget);
      expect(find.text('Si rinde 8 % al año'), findsOneWidget);
      expect(find.textContaining('Al mes, para llegar en'), findsOneWidget);
    });

    testWidgets('desde una meta se abre el simulador', (tester) async {
      await openRoute(tester, Routes.goal('g-emergencia'));
      await tapText(tester, 'Simular una inversión');
      expect(find.text('Tu meta: Fondo de emergencia'), findsOneWidget);
    });

    testWidgets('si la meta no carga, se puede simular igual', (tester) async {
      await openRoute(
        tester,
        Routes.simulatorForGoal('g-emergencia'),
        overrides: [
          plansRepositoryProvider.overrideWith((_) => _BrokenGoals()),
        ],
      );
      expect(find.text('No pudimos cargar tu meta'), findsOneWidget);
      await writeIn(tester, '¿Cuánto pones cada mes?', '100000');
      expect(find.text('En 5 años tendrías'), findsOneWidget);
    });

    testWidgets('desde una inversión parte de su valor y su tasa', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.simulatorFrom(initial: 3087500, rate: 0.098),
      );
      expect(find.text('9,8 % al año'), findsOneWidget);
      expect(find.text('3.087.500'), findsOneWidget);
    });
  });

  group('Accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('resumen (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(tester, Routes.investments, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/investments_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });

      testWidgets('detalle (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(
          tester,
          Routes.investment('cripto-bitcoin'),
          mode: mode,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/investment_detail_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });

      testWidgets('simulador (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(
          tester,
          Routes.simulatorFrom(initial: 1000000),
          mode: mode,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/investment_simulator_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    for (final route in [
      Routes.investments,
      Routes.investment('cdt-bancolombia'),
      Routes.addInvestment,
      Routes.connectInvestment,
      Routes.simulatorForGoal('g-emergencia'),
    ]) {
      testWidgets('texto al 200 % no se rompe: $route', (tester) async {
        await openRoute(tester, route, textScale: 2);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
