import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const _tall = Size(390, 2600);

const _cedula42 = '{"type":"cedula","number":"1032454242"}';

/// La etiqueta del campo cuando el documento es un NIT.
const nit = 'Número de NIT';

final String _noBusiness = jsonEncode({
  'fullName': 'Camilo Restrepo Gómez',
  'email': 'c@q.app',
  'phone': '+57 310 555 0142',
  'hasBusiness': false,
});

/// Facturas que fallan hasta que `working` sea `true`.
class _FlakyInvoices implements InvoicesRepository {
  bool working = false;

  @override
  Stream<List<Invoice>> watch() =>
      working ? Stream.value(const []) : Stream.error(Exception('falla'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> openRoute(
  WidgetTester tester,
  String route, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    textScale: textScale,
    size: _tall,
    prefs: prefs,
    overrides: overrides,
  );
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);
  const doc = TaxDocument(type: TaxDocumentType.cedula, number: '1032454242');

  group('Documento', () {
    test('últimos dígitos', () {
      expect(doc.lastDigit, 2);
      expect(doc.order, 42);
      expect(doc.masked, 'Cédula •••• 4242');
      expect(doc.isValid, isTrue);
    });

    test('"00" va de último', () {
      const d = TaxDocument(type: TaxDocumentType.nit, number: '900123400');
      expect(d.order, 100);
      expect(d.lastDigit, 0);
    });

    test('dígito de verificación del NIT', () {
      // El de la DIAN: 800.197.268-4.
      expect(verificationDigit('800197268'), 4);
      // Bancolombia: 890.903.938-8.
      expect(verificationDigit('890903938'), 8);
      expect(includesVerificationDigit('8001972684'), isTrue);
      expect(includesVerificationDigit('800197268'), isFalse);
      expect(includesVerificationDigit('8001972685'), isFalse);
      // El de una persona es su cédula de diez números.
      final cedula = '1032454242${verificationDigit('1032454242')}';
      expect(includesVerificationDigit(cedula), isTrue);
    });

    test('un NIT con guion trae su dígito aparte', () {
      expect(readNit('800197268-4'), (number: '800197268', check: 4));
      expect(readNit('800.197.268-4'), (number: '800197268', check: 4));
      // A medio escribir, o con el guion en otro sitio, no hay dígito.
      expect(readNit('800197268-'), (number: '800197268', check: null));
      expect(readNit('800-197268'), (number: '800197268', check: null));
      expect(readNit(''), (number: '', check: null));
    });

    test('para el lector de pantalla no lleva puntos sueltos', () {
      expect(doc.spoken, 'Cédula terminada en 4242');
    });

    test('muy corto no es válido', () {
      expect(
        const TaxDocument(type: TaxDocumentType.cedula, number: '123').isValid,
        isFalse,
      );
    });
  });

  group('Días hábiles', () {
    test('el tercer día hábil de octubre de 2026', () {
      // Jue 1, vie 2, lun 5.
      expect(nthBusinessDay(2026, 10, 3), DateTime(2026, 10, 5));
    });

    test('un mes que empieza en fin de semana', () {
      // 1 de agosto de 2026 es sábado: el primer día hábil es el 3.
      expect(nthBusinessDay(2026, 8, 1), DateTime(2026, 8, 3));
    });
  });

  group('Calendario de referencia', () {
    test('una persona sin negocio solo ve su renta, del año siguiente', () {
      final list = buildTaxCalendar(
        document: doc,
        now: now,
        hasBusiness: false,
      );
      expect(list, hasLength(1));
      expect(list.single.kind, ObligationKind.renta);
      // La de este año (9 de septiembre) ya pasó.
      expect(list.single.due, DateTime(2027, 9, 8));
    });

    test('quien tiene negocio ve retención, PILA y fechas de empleados', () {
      final list = buildTaxCalendar(document: doc, now: now, hasBusiness: true);
      final kinds = list.map((o) => o.kind).toSet();
      expect(kinds, containsAll(ObligationKind.values));
      // Del más cercano al más lejano.
      for (var i = 1; i < list.length; i++) {
        expect(list[i].due.isBefore(list[i - 1].due), isFalse);
      }
      final first = list.first;
      expect(first.kind, ObligationKind.pila);
      expect(first.due, DateTime(2026, 11, 9));
      expect(
        list.firstWhere((o) => o.kind == ObligationKind.retencion).due,
        DateTime(2026, 11, 13),
      );
      expect(
        list
            .where((o) => o.kind == ObligationKind.prima)
            .map((o) => o.due)
            .toSet(),
        {DateTime(2026, 12, 20), DateTime(2027, 6, 30)},
      );
      expect(
        list.every((o) => !o.due.isBefore(DateTime(2026, 10, 24))),
        isTrue,
      );
    });

    test('el último dígito mueve la retención', () {
      const d9 = TaxDocument(type: TaxDocumentType.nit, number: '900123459');
      final r = buildTaxCalendar(
        document: d9,
        now: now,
        hasBusiness: true,
      ).firstWhere((o) => o.kind == ObligationKind.retencion);
      // 9 + (9 - 1) = día hábil 17 de noviembre.
      expect(r.due, nthBusinessDay(2026, 11, 17));
      expect(r.due, isNot(DateTime(2026, 11, 13)));
    });
  });

  group('4x1000 y renta', () {
    test('el límite exento, en millones de pesos', () {
      expect(gmfExemptMillions(2026), 18); // 350 UVT de $52.374
      // Sin la UVT del año nuevo se usa la última conocida.
      expect(gmfExemptMillions(2027), 18);
    });

    test('con los datos de prueba', () async {
      final txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final accounts = await MockAccountsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final gmf = GmfEstimate.of(
        txs,
        debitAccountIds: {
          for (final a in accounts)
            if (!a.isCard) a.id,
        },
        scope: Scope.all,
        now: now,
      );
      // Éxito + Starbucks + Figma + Farmatodo + 2 Rappi; lo de tarjetas no.
      expect(gmf.base, 85400 + 18500 + 142000 + 63200 + 64000);
      expect(gmf.estimated, gmf.base * 4 ~/ 1000);

      final year = YearSummary.of(txs, scope: Scope.all, now: now);
      expect(year.income, 2500000 + 150000 + 1850000 + 2500000 + 1071000);
      expect(year.incomeByCategory.first.$1.id, 'honorarios');
      expect(year.incomeByCategory.first.$2, 6850000 + 1071000);
      expect(year.health, 63200);
    });

    test('en la vista Personal no cuenta lo del negocio', () async {
      final txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final year = YearSummary.of(txs, scope: Scope.personal, now: now);
      // Sin el anticipo y la asesoría del negocio.
      expect(year.income, 150000 + 2500000);
    });
  });

  group('Avisos', () {
    test('una fecha en 3 días avisa; una lejana no', () {
      final soon = Obligation(
        kind: ObligationKind.pila,
        title: 'Seguridad social (PILA)',
        detail: 'Aportes del mes',
        due: DateTime(2026, 10, 27),
      );
      final far = Obligation(
        kind: ObligationKind.renta,
        title: 'Declaración de renta',
        detail: 'Año gravable 2026',
        due: DateTime(2027, 9, 8),
      );
      final notices = buildNotices(
        now: now,
        accounts: const [],
        commitments: const [],
        transactions: const [],
        budgets: const [],
        invoices: const [],
        hasBusiness: true,
        enabled: NoticeKind.values.toSet(),
        obligations: [soon, far],
      );
      expect(notices, hasLength(1));
      expect(notices.single.title, startsWith('Seguridad social (PILA)'));
      expect(notices.single.route, Routes.taxes);
    });
  });

  group('Pantalla', () {
    testWidgets('sin documento ya se ve la fecha del IVA', (tester) async {
      await openRoute(tester, Routes.taxes);
      expect(find.text('Sigue IVA de septiembre y octubre'), findsOneWidget);
      expect(find.text('12 de noviembre'), findsOneWidget);
      expect(find.textContaining('fechas de referencia'), findsOneWidget);
      expect(find.text(r'$813.328'), findsOneWidget);
      // Nada de "ya lo descontamos": depende de cuánto falte.
      expect(
        find.textContaining('cuando faltan 30 días o menos'),
        findsOneWidget,
      );
    });

    testWidgets('pide el documento, dice para qué y valida', (tester) async {
      await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      expect(find.textContaining('solo en este teléfono'), findsOneWidget);
      await tapText(tester, 'Ver mis fechas');
      expect(find.text('Escribe al menos 5 números.'), findsOneWidget);
      await writeIn(tester, 'Número de cédula', '1032454242');
      await tapText(tester, 'Ver mis fechas');
      expect(find.text('Cédula •••• 4242'), findsOneWidget);
      expect(find.text('Declaración de renta'), findsOneWidget);
      expect(find.text('Agrega tu cédula o NIT'), findsNothing);
    });

    testWidgets('"Ver mis fechas" las muestra desde la primera', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      unawaited(container.read(routerProvider).push<void>(Routes.taxes));
      await tester.pumpAndSettle();
      await tapText(tester, 'Agrega tu cédula o NIT');
      await writeIn(tester, 'Número de cédula', '1032454242');
      await tapText(tester, 'Ver mis fechas');
      expect(
        find.text('Sigue Seguridad social (PILA)').hitTestable(),
        findsOneWidget,
      );
    });

    testWidgets('con el NIT ayuda a comprobar el dígito de verificación', (
      tester,
    ) async {
      await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      await tapText(tester, 'NIT');
      await writeIn(tester, nit, '800197268');
      expect(find.textContaining('Dígito de verificación: 4.'), findsOneWidget);
    });

    testWidgets('el NIT se puede escribir como sale en el RUT', (tester) async {
      final container = await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      await tapText(tester, 'NIT');
      // Uno mal copiado no se guarda, y dice cuál va.
      await writeIn(tester, nit, '800.197.268-5');
      await tapText(tester, 'Ver mis fechas');
      expect(
        find.text(
          'Revisa el NIT: con esos números, después del guion va el 4.',
        ),
        findsOneWidget,
      );
      expect(container.read(taxDocumentProvider), isNull);
      await writeIn(tester, nit, '800.197.268-4');
      expect(find.text('El dígito de verificación está bien.'), findsOneWidget);
      await tapText(tester, 'Ver mis fechas');
      // El dígito no se guarda: movería las fechas.
      expect(container.read(taxDocumentProvider)?.number, '800197268');
      expect(find.text('NIT •••• 7268'), findsOneWidget);
    });

    testWidgets('con el dígito pegado, un botón lo quita', (tester) async {
      final container = await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      await tapText(tester, 'NIT');
      await writeIn(tester, nit, '8001972684');
      expect(
        find.text('El 4 parece el dígito de verificación'),
        findsOneWidget,
      );
      await tapText(tester, 'Quitar el 4');
      expect(find.text('800197268'), findsOneWidget);
      expect(find.text('Quitar el 4'), findsNothing);
      await tapText(tester, 'Ver mis fechas');
      expect(container.read(taxDocumentProvider)?.number, '800197268');
    });

    testWidgets('para guardarlo con ese dígito hay que confirmarlo', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      await tapText(tester, 'NIT');
      await writeIn(tester, nit, '8001972684');
      await tapText(tester, 'Ver mis fechas');
      expect(find.text('¿Tu NIT termina en 4?'), findsOneWidget);
      // Cerrar la pregunta no guarda nada.
      await closeSheet(tester);
      expect(container.read(taxDocumentProvider), isNull);
      await tapText(tester, 'Ver mis fechas');
      await tapText(tester, 'Sí, mi NIT termina en 4');
      expect(container.read(taxDocumentProvider)?.number, '8001972684');
    });

    testWidgets('desde la pregunta también se quita, y sigue', (tester) async {
      final container = await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      await tapText(tester, 'NIT');
      await writeIn(tester, nit, '8001972684');
      await tapText(tester, 'Ver mis fechas');
      await tapText(tester, 'Quitar el 4', index: 1);
      expect(container.read(taxDocumentProvider)?.number, '800197268');
      expect(find.text('Número de NIT'), findsNothing);
    });

    testWidgets('al pasar a cédula se quita el guion', (tester) async {
      await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      await tapText(tester, 'NIT');
      await writeIn(tester, nit, '800197268-4');
      await tapText(tester, 'Cédula');
      expect(find.text('800197268'), findsOneWidget);
    });

    testWidgets('con documento: fechas, 4x1000 y lo de la renta', (
      tester,
    ) async {
      await openRoute(tester, Routes.taxes, prefs: {'tax_document': _cedula42});
      expect(find.text('Sigue Seguridad social (PILA)'), findsOneWidget);
      expect(find.text('9 de noviembre'), findsOneWidget);
      expect(find.text('Retención en la fuente'), findsWidgets);
      expect(find.text(r'$373.100'), findsOneWidget);
      expect(find.text(r'$1.492'), findsOneWidget);
      // El límite va en pesos, no en UVT.
      expect(find.textContaining(r'unos $18 millones al mes'), findsOneWidget);
      expect(find.textContaining('UVT'), findsNothing);
      expect(find.text('Para tu renta de 2026'), findsOneWidget);
      expect(find.text(r'$8.071.000'), findsOneWidget);
    });

    testWidgets('en enero sigue a la mano el año que se va a declarar', (
      tester,
    ) async {
      final paid = Transaction(
        id: 'x',
        title: 'Honorarios',
        amount: 4000000,
        kind: TransactionKind.income,
        accountId: 'nequi',
        categoryId: Categories.fees.id,
        ownership: Ownership.personal,
        date: DateTime(2026, 5, 10),
      );
      Future<void> on(DateTime day) async {
        final container = await pumpApp(
          tester,
          size: _tall,
          clock: () => day,
          prefs: {'tax_document': _cedula42},
          overrides: [
            transactionsProvider.overrideWith((_) => Stream.value([paid])),
          ],
        );
        unawaited(container.read(routerProvider).push<void>(Routes.taxes));
        await tester.pumpAndSettle();
      }

      await on(DateTime(2026, 12, 31));
      expect(find.text('Para tu renta de 2026'), findsOneWidget);
      await on(DateTime(2027));
      expect(find.text('Para declarar 2026'), findsOneWidget);
      expect(find.text(r'$4.000.000'), findsWidgets);
      expect(find.text('Lo que va de 2027'), findsOneWidget);
      expect(
        find.textContaining('Es una ayuda con lo que hay en Inti'),
        findsOneWidget,
      );
      // Cuando se le vence a la última cédula, sigue la de este año.
      await on(DateTime(2027, 11, 20));
      expect(find.text('Para declarar 2026'), findsNothing);
      expect(find.text('Para tu renta de 2027'), findsOneWidget);
    });

    testWidgets('lo que se paga en efectivo no tiene 4x1000', (tester) async {
      Account account(String id, AccountKind kind) => Account(
        id: id,
        institution: id,
        kind: kind,
        last4: '',
        ownership: Ownership.personal,
        balance: 500000,
        status: ConnectionStatus.manual,
        lastSync: now,
      );
      Transaction spent(String account, int amount) => Transaction(
        id: account,
        title: 'Mercado',
        amount: amount,
        kind: TransactionKind.expense,
        accountId: account,
        categoryId: Categories.groceries.id,
        ownership: Ownership.personal,
        date: DateTime(2026, 10, 20),
      );
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'tax_document': _cedula42},
        overrides: [
          accountsProvider.overrideWith(
            (_) => Stream.value([
              account('Nequi', AccountKind.wallet),
              account('Efectivo', AccountKind.cash),
            ]),
          ),
          transactionsProvider.overrideWith(
            (_) => Stream.value([
              spent('Nequi', 100000),
              spent('Efectivo', 85000),
            ]),
          ),
        ],
      );
      expect(find.text(r'$100.000'), findsOneWidget);
      expect(find.text(r'$400'), findsOneWidget);
    });

    testWidgets('4x1000 y renta suman toda la plata en cualquier vista', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'tax_document': _cedula42, 'scope': 'personal'},
      );
      expect(find.text(r'$1.492'), findsOneWidget);
      expect(find.text(r'$8.071.000'), findsOneWidget);
      expect(find.textContaining('Suma toda tu plata'), findsNWidgets(2));
    });

    testWidgets('con el negocio oculto dice que igual lo suma', (tester) async {
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'session_user': _noBusiness},
      );
      // La renta y el 4x1000 son de la persona: la cifra no cambia.
      expect(find.text(r'$8.071.000'), findsOneWidget);
      expect(
        find.textContaining('Suma también lo de tu negocio, que tienes oculto'),
        findsNWidgets(2),
      );
      expect(find.textContaining('la personal y la del negocio'), findsNothing);
    });

    testWidgets('a quien no tiene negocio no le habla de uno', (tester) async {
      final all = MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      );
      await tester.runAsync(() async {
        final business = (await all.watch().first).where(
          (t) => t.ownership == Ownership.business,
        );
        await all.updateAll([
          for (final t in business) t.copyWith(ownership: Ownership.personal),
        ]);
      });
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'session_user': _noBusiness},
        overrides: [transactionsRepositoryProvider.overrideWithValue(all)],
      );
      expect(find.text(r'$8.071.000'), findsOneWidget);
      expect(find.textContaining('negocio'), findsNothing);
    });

    testWidgets('si falla una fuente no muestra ceros y reintenta todas', (
      tester,
    ) async {
      final invoices = _FlakyInvoices();
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'tax_document': _cedula42},
        overrides: [invoicesRepositoryProvider.overrideWithValue(invoices)],
      );
      expect(
        find.text('No pudimos cargar tus cifras de impuestos'),
        findsOneWidget,
      );
      // Es una parte de la pantalla: un aviso en su sitio, no otro paisaje.
      expect(find.byType(SectionError), findsOneWidget);
      expect(find.byType(StateView), findsNothing);
      expect(find.text(r'$0'), findsNothing);
      // Las fechas del documento no dependen de esas cifras: siguen ahí.
      expect(find.text('Retención en la fuente'), findsWidgets);
      invoices.working = true;
      await tapText(tester, 'Reintentar');
      expect(find.text(r'$1.492'), findsOneWidget);
    });

    testWidgets('con un número escrito, cerrar la hoja pregunta', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.taxes);
      await tapText(tester, 'Agrega tu cédula o NIT');
      await writeIn(tester, 'Número de cédula', '1032454242');
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar este documento?'), findsOneWidget);
      await tapText(tester, 'Seguir editando');
      expect(find.text('1032454242'), findsOneWidget);
      await closeSheet(tester);
      await tapText(tester, 'Descartar documento');
      expect(find.text('Número de cédula'), findsNothing);
      expect(container.read(taxDocumentProvider), isNull);
    });

    testWidgets('cambiar el documento no borra el que había', (tester) async {
      final container = await openRoute(
        tester,
        Routes.taxes,
        prefs: {'tax_document': _cedula42},
      );
      await tapText(tester, 'Cédula •••• 4242');
      expect(find.text('1032454242'), findsOneWidget);
      await closeSheet(tester);
      expect(container.read(taxDocumentProvider)?.number, '1032454242');
      // Con otro número escrito, se dice que lo que se pierde es el cambio.
      await tapText(tester, 'Cédula •••• 4242');
      await writeIn(tester, 'Número de cédula', '52000111');
      await closeSheet(tester);
      expect(find.text('¿Descartar el cambio?'), findsOneWidget);
      await tapText(tester, 'Descartar cambio');
      expect(container.read(taxDocumentProvider)?.number, '1032454242');
    });

    testWidgets('quitar el documento se puede deshacer', (tester) async {
      final container = await openRoute(
        tester,
        Routes.taxes,
        prefs: {'tax_document': _cedula42},
      );
      await tapText(tester, 'Cédula •••• 4242');
      await tapText(tester, 'Quitar mi documento');
      expect(container.read(taxDocumentProvider), isNull);
      await tapText(tester, 'Deshacer');
      expect(container.read(taxDocumentProvider)?.number, '1032454242');
    });

    testWidgets('un documento dañado se ignora', (tester) async {
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'tax_document': 'no es json'},
      );
      expect(find.text('Agrega tu cédula o NIT'), findsOneWidget);
    });

    testWidgets('sin negocio no hay IVA ni fechas de empleados', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'tax_document': _cedula42, 'session_user': _noBusiness},
      );
      expect(find.textContaining('IVA de'), findsNothing);
      expect(find.text('Prima de servicios'), findsNothing);
      expect(find.text('Declaración de renta'), findsOneWidget);
    });

    testWidgets('sin negocio ni documento invita a armar el calendario', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.taxes,
        prefs: {'session_user': _noBusiness},
      );
      expect(find.text('Arma tu calendario'), findsOneWidget);
      expect(find.text('Agregar mi cédula o NIT'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('impuestos con documento (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(
          tester,
          Routes.taxes,
          mode: mode,
          prefs: {'tax_document': _cedula42},
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/taxes_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('impuestos sin documento (light)', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.taxes);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/taxes_empty.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('texto al 200 % no se rompe', (tester) async {
      await openRoute(
        tester,
        Routes.taxes,
        textScale: 2,
        prefs: {'tax_document': _cedula42},
      );
      expect(tester.takeException(), isNull);
    });
  });
}
