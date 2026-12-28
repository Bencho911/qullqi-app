// Alguien que toca, escribe, arrastra y vuelve sin orden: encuentra lo que
// nadie pensó probar (salir a medias, tocar dos veces, textos absurdos).
//
// En la suite corre unos pocos recorridos. Para buscar más:
//
//   RECORRIDOS=200 PASOS=160 flutter test test/app/random_walk_test.dart
//
// Si falla, dice el número del recorrido y los últimos pasos. Repítelo con
// `DESDE=<número> RECORRIDOS=1`.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/home/domain/home_data.dart';

import '../helpers/pump.dart';
import '../helpers/screens.dart';

const _texts = [
  '',
  'a',
  'Ana',
  '🏦 Banco',
  'Un nombre larguísimo que no cabe en ninguna fila de ningún teléfono jamás',
  '0',
  '1',
  '99999999999999999999',
  '12,5',
  '-3',
  '=1+1',
  'ana@correo.co',
  '   ',
  'Ñandú & Cía. "Ltda"',
];

const _sizes = [
  Size(390, 844),
  Size(320, 640),
  Size(844, 390),
  Size(834, 1194),
];

int _env(String name, int otherwise) =>
    int.parse(Platform.environment[name] ?? '$otherwise');

/// Un recorrido: siempre el mismo para el mismo número.
class _Walk {
  _Walk(this.tester, int seed) : _r = Random(seed);

  final WidgetTester tester;
  final Random _r;
  final List<String> steps = [];
  late final ProviderContainer app;

  /// Lo que salió mal, una vez cada cosa, con los pasos que llevaron ahí.
  final Map<String, String> problems = {};

  void note(Object error, StackTrace? stack) {
    final frames = '$stack'
        .split('\n')
        .where((l) => l.startsWith('#'))
        .map((l) => l.replaceAll(RegExp(r'^#\d+\s+'), '').trim());
    final ours = frames.where((l) => l.contains('package:inti/'));
    // Seis fallas de Flutter 3.47, no de Inti:
    // - Al rehacer el árbol del lector cuando algo se tapa; el siguiente cuadro
    //   la corrige. Quitarla de aquí al actualizar Flutter:
    //   https://github.com/flutter/flutter/issues/195316
    // - Un aviso breve viaja entre pantallas como `Hero`; si se vuelve a mitad
    //   de camino, solo en desarrollo, se queja.
    // - En el calendario de Android, dos toques a "escribir la fecha" sin un
    //   cuadro en medio. Un dedo no alcanza, y la fecha se sigue pudiendo
    //   escribir.
    // - Mientras un paso se desvanece en el siguiente, el mismo aviso breve
    //   está en los dos; si en ese instante se abre otra pantalla, solo en
    //   desarrollo, se queja de que hay dos.
    // - Un interruptor de iOS que se toca antes de dibujarse por primera vez,
    //   en el primer cuadro de una pantalla que apenas entra.
    // - El botón de borrar de un campo que quedó por debajo de lo que se ve
    //   cuenta como un nodo invisible para el lector, solo en desarrollo. Pasa
    //   en la galería del sistema de diseño, que es la única con uno tan abajo.
    const known = [
      '_updateSemanticsNodeGeometry',
      '_HeroFlight.divert',
      'Hero._allHeroesFor.inviteHero',
      '_SwitchPainter.paint',
      'SemanticsOwner.sendSemanticsUpdate',
      '_DatePickerDialogState._handleEntryModeToggle',
    ];
    if (frames.any((l) => known.any(l.contains))) return;
    // Si nada es nuestro, por dónde pasó.
    final where = (ours.isEmpty ? frames.take(8) : ours.take(3)).join(' < ');
    final last = steps.length > 6 ? steps.sublist(steps.length - 6) : steps;
    problems.putIfAbsent(
      '${'$error'.split('\n').first} | $where',
      () => last.join(' > '),
    );
  }

  Future<void> start() async {
    app = await pumpApp(
      tester,
      animations: _r.nextBool(),
      size: _sizes[_r.nextInt(_sizes.length)],
      settle: false,
      latency: Duration(milliseconds: const [0, 60, 700][_r.nextInt(3)]),
    );
    await wait(const Duration(seconds: 2));
  }

  Future<void> wait(Duration time) async {
    const frame = Duration(milliseconds: 100);
    for (var t = Duration.zero; t < time; t += frame) {
      await tester.pump(frame);
    }
  }

  Future<void> step() async {
    final dice = _r.nextInt(100);
    if (dice < 6) {
      _jump();
    } else if (dice < 16) {
      steps.add('atrás');
      await tester.binding.handlePopRoute();
    } else if (dice < 28) {
      await _write();
    } else if (dice < 38) {
      await _drag();
    } else if (dice < 40) {
      steps.add('bloquear');
      app.read(sessionProvider.notifier).lock();
      await tester.pump(const Duration(milliseconds: 100));
      app.read(sessionProvider.notifier).unlock();
    } else {
      await _tap();
    }
    await tester.pump(
      Duration(milliseconds: const [0, 16, 60, 250, 900][_r.nextInt(5)]),
    );
  }

  void _jump() {
    final all = screens
        .where((s) => s.signedIn && !s.lock && s.overrides.isEmpty)
        .toList();
    final s = all[_r.nextInt(all.length)];
    steps.add('ir a ${s.name}');
    final router = app.read(routerProvider);
    if (Routes.isTab(s.route)) {
      router.go(s.route);
    } else {
      unawaited(router.push<void>(s.route, extra: s.extra));
    }
  }

  Element? _any(Iterable<Element> all) {
    final list = all.where((e) {
      final box = e.renderObject;
      return box is RenderBox && box.attached && box.hasSize;
    }).toList();
    return list.isEmpty ? null : list[_r.nextInt(list.length)];
  }

  Offset _center(Element e) {
    final box = e.renderObject! as RenderBox;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  Future<void> _write() async {
    final field = _any(find.byType(EditableText).evaluate());
    if (field == null) return;
    final text = _texts[_r.nextInt(_texts.length)];
    steps.add('escribir "$text"');
    await tester.enterText(find.byElementPredicate((e) => e == field), text);
  }

  Future<void> _drag() async {
    final view = _any(find.byType(Scrollable).evaluate());
    if (view == null) return;
    steps.add('arrastrar');
    await tester.dragFrom(
      _center(view),
      Offset((_r.nextDouble() - 0.5) * 200, (_r.nextDouble() - 0.6) * 600),
    );
  }

  Future<void> _tap() async {
    final target = _any([
      ...find
          .byType(InkWell)
          .evaluate()
          .where((e) => (e.widget as InkWell).onTap != null),
      ...find
          .byType(GestureDetector)
          .evaluate()
          .where((e) => (e.widget as GestureDetector).onTapDown != null),
    ]);
    if (target == null) return;
    final name = find
        .descendant(
          of: find.byElementPredicate((e) => e == target),
          matching: find.byType(Text),
        )
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .whereType<String>()
        .firstOrNull;
    steps.add('tocar ${name ?? 'un ícono'}');
    final at = _center(target);
    await tester.tapAt(at);
    if (_r.nextInt(6) == 0) await tester.tapAt(at);
    // Otra falla de Flutter: si una rueda de fecha se cierra antes de llegar al
    // día que se tocó, queda un error sin dueño. Quien la usa no ve nada, pero
    // la prueba terminaría ahí: se la deja llegar.
    final onWheel = find.byType(CupertinoPicker).evaluate().any((e) {
      final box = e.renderObject! as RenderBox;
      return (box.localToGlobal(Offset.zero) & box.size).contains(at);
    });
    if (onWheel) await wait(const Duration(milliseconds: 400));
  }
}

void main() {
  final from = _env('DESDE', 0);
  for (var seed = from; seed < from + _env('RECORRIDOS', 6); seed++) {
    testWidgets('recorrido $seed', (tester) async {
      debugDefaultTargetPlatformOverride = seed.isEven
          ? TargetPlatform.android
          : TargetPlatform.iOS;
      final report = FlutterError.onError;
      final walk = _Walk(tester, seed);
      // También a quien lo atendía: si el error viene de un trabajo sin dueño,
      // la prueba termina ahí y tiene que saber por qué.
      FlutterError.onError = (d) {
        walk.note(d.exception, d.stack);
        report?.call(d);
      };
      await walk.start();
      final count = _env('PASOS', 120);
      for (var i = 0; i < count; i++) {
        try {
          await walk.step();
        } on Object catch (e, s) {
          walk.note(e, s);
        }
        // Ya quedó anotado; se suelta para seguir.
        tester.takeException();
        // Cerró la sesión: de ahí en adelante ya no hay app que recorrer.
        if (walk.app.read(sessionProvider).status == SessionStatus.signedOut) {
          break;
        }
      }
      await walk.wait(const Duration(seconds: 3));
      final alive =
          walk.app.read(sessionProvider).status == SessionStatus.signedOut ||
          walk.app.read(homeDataProvider).hasValue;
      // Deja correr lo que quedó pendiente antes de soltar la app.
      await tester.pumpWidget(const SizedBox.shrink());
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 6));
      }
      tester.takeException();
      FlutterError.onError = report;
      debugDefaultTargetPlatformOverride = null;
      expect(alive, isTrue, reason: 'el Inicio se quedó sin datos');
      expect(
        walk.problems,
        isEmpty,
        reason: [
          for (final MapEntry(:key, :value) in walk.problems.entries)
            '$key\n    pasos: $value',
        ].join('\n'),
      );
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
