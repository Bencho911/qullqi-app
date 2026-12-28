import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

import '../../helpers/actions.dart';
import 'support.dart';

/// La primera vez [provider] no responde nunca; al volver a pedirlo, sí.
Override _silentOnce<T>(
  StreamProvider<T> provider,
  Stream<T> Function(Ref ref) source,
) {
  var asked = 0;
  return provider.overrideWith(
    (ref) => ++asked == 1 ? StreamController<T>().stream : source(ref),
  );
}

/// Una carga que no termina deja volver a pedir el dato: avisar que se demora
/// sin decir qué hacer es dejar a la persona mirando bloques grises.
void main() {
  Override invoices() => _silentOnce(
    invoicesProvider,
    (ref) => ref.watch(invoicesRepositoryProvider).watch(),
  );
  Override bills() => _silentOnce(
    billsProvider,
    (ref) => ref.watch(billsRepositoryProvider).watch(),
  );
  Override movements() => _silentOnce(
    transactionsProvider,
    (ref) => ref.watch(transactionsRepositoryProvider).watch(),
  );
  Override people() => _silentOnce(
    accountantInvitesProvider,
    (ref) => ref.watch(accountantRepositoryProvider).watch(),
  );
  Override quotes() => _silentOnce(
    quotesProvider,
    (ref) => ref.watch(quotesRepositoryProvider).watch(),
  );
  Override templates() => _silentOnce(
    invoiceTemplatesProvider,
    (ref) => ref.watch(invoiceTemplatesRepositoryProvider).watch(),
  );
  Override links() => _silentOnce(
    paymentLinksProvider,
    (ref) => ref.watch(paymentLinksRepositoryProvider).watch(),
  );

  for (final (screen, route, silent, seen)
      in <(String, String, Override Function(), String)>[
        ('Tu negocio', Routes.businessHub, bills, 'Ganancia de octubre'),
        ('Facturas', Routes.invoices, invoices, 'Vencidas  1'),
        ('Una factura', Routes.invoice('f-42'), invoices, 'Ya me pagaron'),
        ('IVA', Routes.iva, movements, 'IVA de tus gastos'),
        (
          'Pagos por confirmar',
          Routes.reconcile,
          movements,
          'Es el mismo valor',
        ),
        ('Proveedores', Routes.bills, bills, 'Vencidos  1'),
        (
          'Contador, el archivo',
          Routes.accountant,
          bills,
          'Compras a proveedores',
        ),
        (
          'Contador, quién lo ve',
          Routes.accountant,
          people,
          'Con acceso desde el 25 de agosto',
        ),
        ('Cotizaciones', Routes.quotes, quotes, 'Por responder  1'),
        ('Una cotización', Routes.quote('q-3'), quotes, 'El cliente la aceptó'),
        (
          'Mensuales',
          Routes.invoiceTemplates,
          templates,
          'Registradas en octubre  1',
        ),
        ('Enlaces de pago', Routes.paymentLinks, links, 'Activos  1'),
        (
          'Enlace de una factura',
          Routes.newPaymentLinkFor('f-42'),
          invoices,
          '¿Hasta cuándo sirve?',
        ),
        ('Impuestos', Routes.taxes, movements, '4x1000 de octubre'),
        ('Resumen', Routes.summaries, movements, 'En qué se fue'),
        (
          'Gastos de una categoría',
          Routes.categoryExpenses(
            'mercado',
            DateTime(2026, 10),
            DateTime(2026, 10, 24),
          ),
          movements,
          'Gastaste en Mercado',
        ),
      ]) {
    testWidgets('$screen: si tarda de más, deja reintentar', (tester) async {
      await openRoute(
        tester,
        route,
        size: const Size(390, 2600),
        overrides: [silent()],
      );
      expect(find.text(seen), findsNothing);
      expect(find.text('Reintentar'), findsNothing);

      await tester.pump(slowAfter + const Duration(seconds: 1));
      expect(find.textContaining('Está tardando más'), findsOneWidget);
      await tapText(tester, 'Reintentar');
      // Lo que apenas se ve ahora también pide lo suyo.
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text(seen), findsWidgets);
      expect(find.textContaining('Está tardando más'), findsNothing);
    });
  }
}
