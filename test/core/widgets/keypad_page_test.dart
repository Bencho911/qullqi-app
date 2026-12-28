import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';
import '../../helpers/screens.dart';
import '../../helpers/screens/movimientos.dart' show cannotAdd, offline;

/// Las pantallas donde se escribe un monto.
final List<String> _amountRoutes = [
  Routes.addExpense,
  Routes.addIncome,
  Routes.moveMoney,
  Routes.contribute('g-emergencia'),
  Routes.updateInvestment('fondo-tyba'),
  Routes.addSharedExpense('g-casa'),
  Routes.newDebt,
  Routes.splitBill,
];

/// Donde menos cabe.
const List<(String, Size, double)> _tight = [
  ('320 × 640', Size(320, 640), 1),
  ('360 × 640 con letra al 200 %', Size(360, 640), 2),
  ('acostado', Size(640, 360), 1),
];

/// La franja del pie.
final Finder _offlineNote = find.textContaining('Sin internet.');

Finder _key(String k) =>
    find.descendant(of: find.byType(NumberPad), matching: find.text(k));

/// El teclado se ve completo y se puede tocar.
void _expectKeypad({String? reason}) {
  for (final k in ['1', '9', '000', '0']) {
    expect(_key(k).hitTestable(), findsOneWidget, reason: '$reason, tecla $k');
  }
}

class _Expense extends StatefulWidget {
  const _Expense();

  @override
  State<_Expense> createState() => _ExpenseState();
}

class _ExpenseState extends State<_Expense> {
  String _digits = '';

  @override
  Widget build(BuildContext context) => KeypadPage(
    title: 'Gasto',
    amount: AmountDisplay(label: '¿Cuánto gastaste?', digits: _digits),
    belowAmount: BanknoteBar(onAdd: (_) {}),
    fields: [for (var i = 0; i < 4; i++) AppField(label: 'Dato $i')],
    keypad: AmountKeypad(
      digits: _digits,
      onChanged: (d) => setState(() => _digits = d),
    ),
    action: AppButton(
      label: 'Guardar gasto',
      onPressed: () => showToast(context, 'Guardamos el gasto'),
    ),
  );
}

void main() {
  // Los teléfonos donde antes no se veían las teclas.
  for (final (name, size, scale) in [
    ('un teléfono normal', const Size(390, 844), 1.0),
    ('360 × 640', const Size(360, 640), 1.0),
    ('iPhone SE', const Size(375, 667), 1.0),
    ('horizontal', const Size(844, 390), 1.0),
    ('texto al 130 %', const Size(360, 740), 1.3),
    ('tableta', const Size(834, 1194), 1.0),
  ]) {
    testWidgets('en $name se escribe el monto y se guarda sin desplazar', (
      tester,
    ) async {
      tester.view
        ..padding = const FakeViewPadding(top: 48, bottom: 48)
        ..viewPadding = const FakeViewPadding(top: 48, bottom: 48);
      await pumpScreen(tester, const _Expense(), size: size, textScale: scale);
      for (final k in ['7', '8', '9', '4', '1', '0', '000']) {
        final key = find.descendant(
          of: find.byType(NumberPad),
          matching: find.text(k),
        );
        expect(key.hitTestable(), findsOneWidget, reason: 'tecla $k');
      }
      await tester.tap(
        find.descendant(of: find.byType(NumberPad), matching: find.text('8')),
      );
      await tester.pump();
      expect(find.text(r'$8').hitTestable(), findsOneWidget);
      expect(find.text('Guardar gasto').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('en 320 px con texto al 200 % se llega a todo', (tester) async {
    await pumpScreen(
      tester,
      KeypadPage(
        title: 'Separar plata',
        // Con esta pregunta el cielo no deja sitio: se desliza con los datos.
        amount: const AmountDisplay(
          label: '¿Cuánto separas para Viaje de fin de año a San Andrés?',
          digits: '',
          note: r'Faltan $3.900.000 para completarla.',
        ),
        fields: [for (var i = 0; i < 4; i++) AppField(label: 'Dato $i')],
        keypad: AmountKeypad(digits: '', onChanged: (_) {}),
        action: AppButton(label: 'Separar plata', onPressed: () {}),
      ),
      size: const Size(320, 640),
      textScale: 2,
    );
    await tester.scrollUntilVisible(
      find.text('Dato 3'),
      80,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Dato 3').hitTestable(), findsOneWidget);
    for (final k in ['1', '0', '000']) {
      final key = find.descendant(
        of: find.byType(NumberPad),
        matching: find.text(k),
      );
      expect(key.hitTestable(), findsOneWidget, reason: 'tecla $k');
      // El número se ajusta a su tecla en vez de cortarse.
      final number = find.ancestor(of: key, matching: find.byType(FittedBox));
      expect(
        tester.getSize(number.first).height,
        lessThanOrEqualTo(NumberPad.keyHeight(tester.element(key))),
      );
    }
  });

  group('Sin internet', () {
    for (final (name, size, scale) in _tight) {
      testWidgets('toda pantalla de monto lo dice, y nada se tapa: $name', (
        tester,
      ) async {
        final container = await openAt(
          tester,
          _amountRoutes.first,
          size: size,
          textScale: scale,
          overrides: [offline],
        );
        for (final route in _amountRoutes) {
          if (route != _amountRoutes.first) {
            await push(tester, container, route);
          }
          expect(_offlineNote.hitTestable(), findsOneWidget, reason: route);
          _expectKeypad(reason: route);
          final action = tester
              .widget<KeypadPage>(find.byType(KeypadPage).last)
              .action;
          expect(find.byWidget(action).hitTestable(), findsOneWidget);
          container.read(routerProvider).pop();
          await tester.pumpAndSettle();
        }
      });
    }

    testWidgets('con la letra al 200 % lo dice corto y deja ver la cifra', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await pumpApp(
        tester,
        size: const Size(360, 640),
        textScale: 2,
        overrides: [offline],
      );
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      final figure = find.descendant(
        of: find.byType(Figure),
        matching: find.byType(MoneyText),
      );
      final note = tester.getRect(_offlineNote.hitTestable());
      expect(tester.getRect(figure.first).bottom, lessThan(note.top));
      // Al lector se lo dice completo.
      expect(
        tester.getSemantics(_offlineNote.hitTestable()).label,
        'Sin internet. Ves lo último que guardamos.',
      );
      handle.dispose();
    });

    testWidgets('acostado, el pie llega a los dos lados de la pantalla', (
      tester,
    ) async {
      const camera = FakeViewPadding(left: 118, right: 118, bottom: 42);
      tester.view
        ..padding = camera
        ..viewPadding = camera;
      await openAt(
        tester,
        Routes.newGoal,
        size: const Size(844, 390),
        overrides: [offline],
      );
      final bar = tester.getRect(find.byType(ActionBar));
      expect((bar.left, bar.right), (0, 844));
      // Lo que se lee y lo que se toca sí esquivan la cámara.
      final button = find.descendant(
        of: find.byType(ActionBar),
        matching: find.byType(AppButton),
      );
      expect(tester.getRect(button.first).left, greaterThan(59));
      expect(tester.getRect(_offlineNote).left, greaterThan(59));
    });
  });

  group('Si no se pudo guardar', () {
    for (final (name, size, scale) in [
      ('un teléfono normal', phone, 1.0),
      ..._tight,
    ]) {
      testWidgets('lo dice completo y sin tapar el teclado: $name', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await openAt(
          tester,
          Routes.addExpense,
          size: size,
          textScale: scale,
          overrides: [cannotAdd],
        );
        await typeAmount(tester, '85400');
        final button = find.widgetWithText(AppButton, 'Registrar gasto');
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        final said = find.textContaining('No pudimos guardar el gasto');
        expect(said.hitTestable(), findsOneWidget);
        expect(
          tester.getSemantics(said),
          isSemantics(
            isLiveRegion: true,
            label: 'No pudimos guardar el gasto. Lo que escribiste sigue aquí.',
          ),
        );
        // Al tocar se quita: tiene que caber entero, sin deslizar.
        final notice = tester.getRect(find.byType(InlineNotice));
        final keypad = tester.getRect(find.byType(NumberPad));
        final bar = tester.getRect(find.byType(AppBar));
        expect(notice.overlaps(keypad), isFalse);
        expect(notice.top, greaterThanOrEqualTo(bar.bottom - 0.5));
        expect(notice.bottom, lessThan(tester.getRect(button).top));
        // Se sigue viendo cuánto era.
        expect(find.text(r'$85.400').hitTestable(), findsOneWidget);
        _expectKeypad(reason: name);

        // La primera tecla ya corrige.
        await tester.tap(_key('0'));
        await tester.pumpAndSettle();
        expect(said, findsNothing);
        expect(find.text(r'$854.000').hitTestable(), findsOneWidget);
        // Si vuelve a fallar, lo vuelve a decir.
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(said.hitTestable(), findsOneWidget);
        handle.dispose();
      });
    }
  });

  testWidgets('la falla no deja un dato a medio ver', (tester) async {
    await openAt(
      tester,
      Routes.addExpense,
      size: const Size(320, 480),
      overrides: [cannotAdd, offline],
    );
    final account = find.text('Pagaste con', skipOffstage: false);
    await typeAmount(tester, '85400');
    await tester.tap(find.widgetWithText(AppButton, 'Registrar gasto'));
    await tester.pumpAndSettle();
    // Queda menos que un control entre la barra y el aviso.
    final free =
        tester.getRect(find.byType(InlineNotice)).top -
        tester.getRect(find.byType(AppBar)).bottom;
    expect(free, inExclusiveRange(0, AppSize.touch));
    expect(find.byType(PickField), findsNothing);
    expect(account, findsOneWidget);
    // Lo escrito sigue a la vista, en la barra, y al tocar vuelve todo.
    expect(find.text(r'$85.400').hitTestable(), findsOneWidget);
    await tester.tap(_key('0'));
    await tester.pumpAndSettle();
    expect(find.byType(PickField), findsWidgets);
    expect(find.text(r'$854.000').hitTestable(), findsOneWidget);
  });

  testWidgets('después de una falla, el primer toque a un dato ya lo abre', (
    tester,
  ) async {
    try {
      await openScreen(
        tester,
        screens.firstWhere((s) => s.name == '21m-gasto-falla'),
        size: const Size(360, 640),
      );
      expect(find.byType(InlineNotice), findsOneWidget);
      // Un dedo de verdad: entre bajar y levantar pasan varios cuadros.
      final account = find.text('Pagaste con').hitTestable();
      final finger = await tester.startGesture(tester.getCenter(account));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.byType(InlineNotice), findsNothing);
      expect(find.byType(AccountBadge), findsWidgets);
      expect(find.text('Agregar una cuenta'), findsOneWidget);
    } finally {
      resetPlatform();
    }
  });

  testWidgets('con un teclado físico, corregir también quita la falla', (
    tester,
  ) async {
    await openAt(tester, Routes.addExpense, overrides: [cannotAdd]);
    await typeAmount(tester, '85400');
    await tester.tap(find.widgetWithText(AppButton, 'Registrar gasto'));
    await tester.pumpAndSettle();
    final said = find.textContaining('No pudimos guardar el gasto');
    expect(said, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(find.text(r'$8.540'), findsOneWidget);
    expect(said, findsNothing);
  });

  testWidgets('al subir el teclado del teléfono, el campo de la hoja no pierde '
      'el foco, y al cerrarla vuelve al monto', (tester) async {
    await openAt(tester, Routes.addExpense);
    await tapText(tester, 'Agregar, si quieres');
    final shop = find.byType(EditableText).first;
    await tester.tap(shop);
    // En un iPhone deja tan poco lugar que la pantalla de atrás se acomoda.
    void keyboard(double height) => tester.view.viewInsets = FakeViewPadding(
      bottom: height * tester.view.devicePixelRatio,
    );
    keyboard(336);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(shop).focusNode.hasFocus, isTrue);
    await tester.enterText(shop, 'Papelería');
    keyboard(0);
    await tapText(tester, 'Usar estos datos');
    expect(find.text('Papelería'), findsOneWidget);
    // El teclado de verdad vuelve a escribir la cifra.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
    await tester.pumpAndSettle();
    expect(find.text(r'$7'), findsOneWidget);
  });

  testWidgets('con una hoja encima, el teclado del teléfono no mueve la '
      'pantalla de atrás', (tester) async {
    try {
      await openScreen(
        tester,
        screens.firstWhere((s) => s.name == '21c-gasto-comercio'),
        platform: TargetPlatform.iOS,
      );
      final pad = find.byType(NumberPad);
      final before = tester.element(pad);
      final place = tester.getRect(pad);
      // Como el sistema: mientras sube, el margen de los gestos se va.
      final ratio = tester.view.devicePixelRatio;
      for (final up in [12.0, 34.0, 180.0, 336.0]) {
        tester.view
          ..viewInsets = FakeViewPadding(bottom: up * ratio)
          ..padding = FakeViewPadding(
            top: 59 * ratio,
            bottom: math.max(0, 34 - up) * ratio,
          );
        await tester.pump();
        expect(tester.element(pad), same(before), reason: 'a $up');
        expect(tester.getRect(pad), place, reason: 'a $up');
      }
      // La hoja sí sube con él.
      expect(
        tester.getRect(find.text('Usar estos datos')).bottom,
        lessThan(844 - 336),
      );
    } finally {
      resetPlatform();
    }
  });

  // Con mala señal, lo que se eliminó antes se confirma cuando ya se escribe el
  // monto: sobre las teclas, "42.000" quedaba en "42" y borrar era "Deshacer".
  for (final (size, scale) in [
    (const Size(360, 640), 1.0),
    (phone, 1.0),
    (phone, 1.3),
    (const Size(412, 915), 1.0),
  ]) {
    testWidgets('un aviso que llega tarde deja libres las teclas '
        '(${size.width}, x$scale)', (tester) async {
      await openAt(tester, Routes.addExpense, size: size, textScale: scale);
      showToast(
        tester.element(find.byType(NumberPad)),
        'Eliminamos Mercado del barrio',
        actionLabel: 'Deshacer',
        onAction: () => fail('se tocó una tecla'),
      );
      await tester.pumpAndSettle();
      final toast = tester.getRect(find.byType(SnackBar));
      final pad = tester.getRect(find.byType(NumberPad));
      expect(toast.bottom, lessThanOrEqualTo(pad.top + 1));
      expect(find.text('Deshacer').hitTestable(), findsOneWidget);
      for (final key in ['4', '2', '000', '7', '8', '9', '0']) {
        await tester.tap(_key(key));
        await tester.pump();
      }
      await tester.tap(find.bySemanticsLabel(RegExp('^Borrar último')).last);
      await tester.pumpAndSettle();
      expect(find.text(r'$42.000.789').hitTestable(), findsOneWidget);
    });
  }

  // Acostado, a media pantalla o con la letra al doble puede no haber dónde
  // ponerlo: ahí espera a que se cierre.
  for (final (size, scale, waits) in [
    (const Size(844, 390), 1.0, true),
    (const Size(390, 440), 1.0, false),
    (const Size(390, 400), 1.0, true),
    (const Size(360, 640), 2.0, false),
    (const Size(320, 568), 2.0, true),
  ]) {
    testWidgets('un aviso que llega tarde nunca queda sobre las teclas '
        '(${size.width}×${size.height}, x$scale)', (tester) async {
      final container = await openAt(
        tester,
        Routes.addExpense,
        size: size,
        textScale: scale,
      );
      showToast(
        lastingContext(tester.element(find.byType(NumberPad))),
        'Eliminamos Mercado del barrio',
        actionLabel: 'Deshacer',
        onAction: () {},
      );
      await tester.pumpAndSettle();
      if (waits) {
        expect(find.byType(SnackBar), findsNothing);
      } else {
        expect(
          tester.getRect(find.byType(SnackBar)).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(NumberPad)).top + 1),
        );
      }
      container.read(routerProvider).pop();
      await tester.pumpAndSettle();
      expect(find.text('Deshacer').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('el aviso breve nunca tapa el botón', (tester) async {
    await pumpScreen(tester, const _Expense());
    await tester.tap(find.text('Guardar gasto'));
    await tester.pumpAndSettle();
    expect(find.text('Guardamos el gasto'), findsOneWidget);
    expect(find.text('Guardar gasto').hitTestable(), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(AppButton)).dy),
    );
  });
}
