import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/storage/prefs.dart';

import '../helpers/actions.dart';
import '../helpers/pump.dart';

Finder scopeOption(String label) =>
    find.descendant(of: find.byType(ScopeSwitcher), matching: find.text(label));

Finder tab(String label) => find.bySemanticsLabel(RegExp('^$label, pestaña'));

final Finder onHome = find.text('Disponible para gastar');

/// Teléfono sin red, para ver el aviso.
class _Offline implements ConnectionMonitor {
  @override
  Stream<bool> watch() => Stream.value(false);
}

void main() {
  group('Navegación principal', () {
    testWidgets('abre en Inicio con la cifra, la vista y la barra', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(onHome, findsOneWidget);
      for (final s in Scope.values) {
        expect(scopeOption(s.label), findsOneWidget);
      }
      for (final t in ['Inicio', 'Movimientos', 'Planes', 'Cuentas']) {
        expect(tab(t), findsOneWidget);
      }
      expect(find.byTooltip('Registrar o mover plata'), findsOneWidget);
    });

    testWidgets('cambia de pestaña al instante y marca la activa', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester);
      await tester.tap(tab('Cuentas'));
      // Un solo cuadro: sin fundidos entre pestañas.
      await tester.pump();
      expect(onHome, findsNothing);
      expect(
        tester.getSemantics(tab('Cuentas')),
        isSemantics(isButton: true, isSelected: true, hasTapAction: true),
      );
      // La pestaña termina de cargar lo suyo.
      await tester.pumpAndSettle();
      handle.dispose();
    });

    testWidgets('atrás desde otra pestaña vuelve a Inicio', (tester) async {
      await pumpApp(tester);
      await tester.tap(tab('Planes'));
      await tester.pumpAndSettle();
      expect(onHome, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(onHome, findsOneWidget);
    });

    testWidgets('tocar la pestaña activa sube al inicio de la lista', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.textContaining('Por resolver').hitTestable(), findsNothing);
      await tester.tap(tab('Inicio'));
      await tester.pumpAndSettle();
      expect(onHome.hitTestable(), findsOneWidget);
    });
  });

  group('Vista Todo, Personal o Negocio', () {
    testWidgets('la vista elegida se guarda', (tester) async {
      final container = await pumpApp(tester);
      expect(container.read(scopeProvider), Scope.all);
      await tester.tap(scopeOption('Negocio'));
      await tester.pumpAndSettle();
      expect(container.read(scopeProvider), Scope.business);
      expect(
        container.read(sharedPreferencesProvider).getString('scope'),
        'business',
      );
    });

    testWidgets('al abrir recuerda la última vista', (tester) async {
      final container = await pumpApp(tester, prefs: {'scope': 'personal'});
      expect(container.read(scopeProvider), Scope.personal);
    });

    testWidgets('si no cabe, se elige en una lista', (tester) async {
      final container = await pumpApp(tester, textScale: 2);
      await tapNamed(tester, RegExp('^Ves: Todo'));
      expect(find.text('¿Qué quieres ver?'), findsOneWidget);
      await tapText(tester, 'Solo lo del negocio');
      expect(container.read(scopeProvider), Scope.business);
    });
  });

  group('Botón +', () {
    testWidgets('lo de todos los días va primero y abre su pantalla', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapNamed(tester, 'Registrar o mover plata');
      expect(find.text('¿Qué quieres hacer?'), findsOneWidget);
      for (final a in [
        'Registrar gasto',
        'Registrar ingreso',
        'Mover plata',
        'Dividir una cuenta',
        'Registrar factura',
        'Escanear factura',
        'Importar extracto',
      ]) {
        expect(find.text(a), findsOneWidget, reason: a);
      }
      await tapText(tester, 'Registrar gasto');
      expect(find.text('¿Qué quieres hacer?'), findsNothing);
      await closeTask(tester);
      expect(onHome, findsOneWidget);
    });
  });

  group('Barra de arriba', () {
    testWidgets('el avatar abre el perfil', (tester) async {
      await pumpApp(tester);
      await tapNamed(tester, 'Tu perfil');
      expect(onHome, findsNothing);
      await goBack(tester);
      expect(onHome, findsOneWidget);
    });

    testWidgets('la campana cuenta lo que hay por resolver', (tester) async {
      await pumpApp(tester);
      await tapNamed(tester, RegExp(r'^Avisos, \d+ por resolver$'));
      expect(find.text('Avisos'), findsWidgets);
    });
  });

  testWidgets('sin internet lo dice sin tapar lo guardado', (tester) async {
    await pumpApp(
      tester,
      overrides: [connectionMonitorProvider.overrideWithValue(_Offline())],
    );
    expect(
      find.text('Sin internet. Ves lo último que guardamos.'),
      findsOneWidget,
    );
    expect(onHome, findsOneWidget);
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('hoja del + (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, mode: mode);
        await tapNamed(tester, 'Registrar o mover plata');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/shell_add_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }
  });
}
