import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/transactions/presentation/widgets/account_choice.dart';

import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

/// Una Visa con ese saldo: negativo, el banco quedó debiendo.
Account _visa(
  int balance, {
  ConnectionStatus status = ConnectionStatus.connected,
}) => Account(
  id: 'visa',
  institution: 'Bancolombia',
  nickname: 'Visa',
  kind: AccountKind.creditCard,
  last4: '4521',
  ownership: Ownership.personal,
  balance: balance,
  creditLimit: 5000000,
  statementBalance: 0,
  minimumPayment: 0,
  interestRate: 0.27,
  paymentDue: DateTime(2026, 10, 27),
  status: status,
  lastSync: testNow,
);

class _Fixed implements AccountsRepository {
  const _Fixed(this.items);

  final List<Account> items;

  @override
  Stream<List<Account>> watch() => Stream.value(items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Override _only(Account card) =>
    accountsRepositoryProvider.overrideWith((_) => _Fixed([card]));

const _inFavor = r'A tu favor $180.000';
const _spoken = 'Tarjeta Visa terminada en 4521. A tu favor 180.000 pesos';

void main() {
  testWidgets('el detalle dice cuánto quedó a favor, no «Debes 0»', (
    tester,
  ) async {
    await openAt(
      tester,
      Routes.account('visa'),
      overrides: [_only(_visa(-180000))],
    );
    expect(find.text('A tu favor'), findsOneWidget);
    expect(headline('180.000 pesos'), findsOneWidget);
    expect(find.text('Debes'), findsNothing);
    // No hay nada que pagar.
    expect(find.text('Pagar tarjeta'), findsNothing);
  });

  testWidgets('la fila de Cuentas y la del Inicio también', (tester) async {
    final handle = tester.ensureSemantics();
    final container = await pumpApp(
      tester,
      size: const Size(390, 1900),
      overrides: [_only(_visa(-180000))],
    );
    // En el Inicio la cuenta es una tarjeta con su palabra encima de la cifra.
    expect(find.text('A tu favor'), findsOneWidget);
    expect(find.bySemanticsLabel(_spoken), findsOneWidget);
    container.read(routerProvider).go(Routes.accounts);
    await tester.pumpAndSettle();
    expect(find.text(_inFavor), findsOneWidget);
    expect(find.text('No debes nada'), findsNothing);
    // Se oye una sola vez, y sin "Debes 0 pesos".
    expect(find.bySemanticsLabel(_spoken), findsOneWidget);
    handle.dispose();
  });

  testWidgets('con el permiso vencido se oyen las dos cosas', (tester) async {
    final handle = tester.ensureSemantics();
    final container = await pumpApp(
      tester,
      overrides: [
        _only(_visa(-180000, status: ConnectionStatus.needsReconnect)),
      ],
    );
    container.read(routerProvider).go(Routes.accounts);
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        RegExp('^${RegExp.escape(_spoken)}. Venció el permiso'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('al elegirla para pagar algo, igual', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: AccountField(
          label: 'Hacia',
          account: _visa(-180000),
          onTap: () {},
        ),
      ),
    );
    expect(find.text(_inFavor), findsOneWidget);
    expect(find.textContaining(r'Debes $0'), findsNothing);
  });

  testWidgets('y al elegirla para registrar una compra', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(
      tester,
      Scaffold(
        body: AccountChoice(
          label: 'Pagaste con',
          account: _visa(-180000),
          onTap: () {},
        ),
      ),
    );
    expect(find.text(_inFavor), findsOneWidget);
    expect(
      find.bySemanticsLabel('Pagaste con: $_spoken. Cambiar'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('con la letra al 200 % la cifra no se parte', (tester) async {
    for (final field in [AccountField.new, AccountChoice.new]) {
      await pumpScreen(
        tester,
        size: const Size(320, 640),
        textScale: 2,
        Scaffold(
          body: field(
            label: 'Desde',
            account: _visa(-1234567890),
            onTap: () {},
            error: 'No alcanza.',
          ),
        ),
      );
      final holds = find.text(r'A tu favor $1.234.567.890');
      final style = tester.renderObject<RenderParagraph>(
        find.descendant(of: holds, matching: find.byType(RichText)),
      );
      // La cifra entera en un renglón, aunque la frase tome dos.
      final figure = style.getBoxesForSelection(
        const TextSelection(baseOffset: 11, extentOffset: 25),
      );
      expect(figure.map((b) => b.top.round()).toSet(), hasLength(1));
      expect(tester.getRect(holds).right, lessThanOrEqualTo(320));
    }
  });

  testWidgets('sin deber y sin nada a favor, sigue como estaba', (
    tester,
  ) async {
    await openAt(tester, Routes.account('visa'), overrides: [_only(_visa(0))]);
    expect(find.text('Debes'), findsOneWidget);
    expect(find.text('No debes nada en esta tarjeta.'), findsOneWidget);
    expect(find.text('A tu favor'), findsNothing);
  });

  test('la deuda, el patrimonio y el cupo no cambian', () {
    final card = _visa(-180000);
    expect(card.credit, 180000);
    expect(card.debt, 0);
    expect(card.netValue, 0);
    expect(card.availableCredit, 5000000);
    expect(_visa(50000).credit, 0);
    // Una compra sale primero de ahí.
    expect(card.applyDelta(-50000).credit, 130000);
  });
}
