import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

import 'support.dart';

/// Llega una vez y después falla, como cuando se va el internet.
Stream<T> _onceThenFails<T>(Stream<T> source) async* {
  yield await currentOf(source);
  throw Exception('sin red');
}

/// Lo de ayer nunca se lee como lo de hoy: toda pantalla con cifras dice qué no
/// se pudo actualizar, y lo que ya se veía sigue ahí.
void main() {
  final invoices = invoicesProvider.overrideWith(
    (ref) => _onceThenFails(ref.watch(invoicesRepositoryProvider).watch()),
  );
  final bills = billsProvider.overrideWith(
    (ref) => _onceThenFails(ref.watch(billsRepositoryProvider).watch()),
  );
  final movements = transactionsProvider.overrideWith(
    (ref) => _onceThenFails(ref.watch(transactionsRepositoryProvider).watch()),
  );
  final accounts = accountsProvider.overrideWith(
    (ref) => _onceThenFails(ref.watch(accountsRepositoryProvider).watch()),
  );
  final people = accountantInvitesProvider.overrideWith(
    (ref) => _onceThenFails(ref.watch(accountantRepositoryProvider).watch()),
  );
  final quotes = quotesProvider.overrideWith(
    (ref) => _onceThenFails(ref.watch(quotesRepositoryProvider).watch()),
  );
  final templates = invoiceTemplatesProvider.overrideWith(
    (ref) =>
        _onceThenFails(ref.watch(invoiceTemplatesRepositoryProvider).watch()),
  );
  final links = paymentLinksProvider.overrideWith(
    (ref) => _onceThenFails(ref.watch(paymentLinksRepositoryProvider).watch()),
  );

  for (final (screen, route, failing, what, seen)
      in <(String, String, Override, String, String)>[
        (
          'Tu negocio',
          Routes.businessHub,
          bills,
          'lo que debes a proveedores',
          r'$630.000',
        ),
        (
          'Tu negocio, por las mensuales',
          Routes.businessHub,
          templates,
          'tus facturas mensuales',
          r'$2.856.000',
        ),
        ('Facturas', Routes.invoices, invoices, 'tus facturas', 'Vencidas  1'),
        (
          'Facturas, por los pagos por confirmar',
          Routes.invoices,
          movements,
          'tus movimientos',
          '1 pago por confirmar',
        ),
        (
          'Una factura',
          Routes.invoice('f-42'),
          invoices,
          'tus facturas',
          'Vence en 4 días.',
        ),
        ('IVA', Routes.iva, movements, 'tus movimientos', r'$836.000'),
        (
          'Pagos por confirmar',
          Routes.reconcile,
          invoices,
          'tus facturas',
          'Es el mismo valor',
        ),
        (
          'Proveedores',
          Routes.bills,
          bills,
          'lo que debes a proveedores',
          'Vencidos  1',
        ),
        (
          'Contador',
          Routes.accountant,
          people,
          'las invitaciones a tu contador',
          'Con acceso desde el 25 de agosto',
        ),
        (
          'Contador, por el archivo',
          Routes.accountant,
          movements,
          'tus movimientos',
          'Compras a proveedores',
        ),
        (
          'Cotizaciones',
          Routes.quotes,
          quotes,
          'tus cotizaciones',
          'Por responder  1',
        ),
        (
          'Una cotización',
          Routes.quote('q-3'),
          quotes,
          'tus cotizaciones',
          'Diseño de marca',
        ),
        (
          'Mensuales',
          Routes.invoiceTemplates,
          templates,
          'tus facturas mensuales',
          'Studio Norte',
        ),
        (
          'Enlaces de pago',
          Routes.paymentLinks,
          links,
          'tus enlaces de pago',
          'Activos  1',
        ),
        ('Impuestos', Routes.taxes, accounts, 'tus cuentas', r'$1.492'),
        (
          'Facturas, vacía',
          Routes.invoices,
          invoicesProvider.overrideWith(
            (ref) => _onceThenFails(Stream.value(const [])),
          ),
          'tus facturas',
          'Anota lo que te deben',
        ),
        (
          'Enlaces de pago, vacía',
          Routes.paymentLinks,
          paymentLinksProvider.overrideWith(
            (ref) => _onceThenFails(Stream.value(const [])),
          ),
          'tus enlaces de pago',
          'Crea un enlace por un valor',
        ),
      ]) {
    testWidgets('$screen: dice qué no se pudo actualizar', (tester) async {
      await openRoute(
        tester,
        route,
        size: const Size(390, 2600),
        overrides: [failing],
      );
      expect(find.text('No pudimos actualizar $what'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      expect(find.text(seen), findsWidgets);
    });

    testWidgets('$screen: si todo llegó, no dice nada', (tester) async {
      await openRoute(tester, route, size: const Size(390, 2600));
      expect(find.textContaining('No pudimos actualizar'), findsNothing);
    });
  }
}
