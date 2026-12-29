import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/institution_colors.dart';
import 'package:inti/core/widgets/keypad.dart';

import '../../helpers/contrast.dart';

/// Pares que la app usa de verdad: qué va encima de qué, y el mínimo de WCAG
/// 2.2 AA (4,5:1 en texto; 3:1 en controles e íconos).
List<(String, Color, Color, double)> _pairs(AppColors c) => [
  for (final (name, back) in [
    ('página', c.page),
    ('grupo', c.group),
    ('hoja', c.surface),
    ('relleno', c.soft),
    ('presionado', c.softPressed),
    ('cielo', c.sky),
    ('cielo suave', c.skySoft),
  ])
    ('tinta sobre $name', c.ink, back, 4.5),
  for (final (name, back) in [
    ('página', c.page),
    ('grupo', c.group),
    ('hoja', c.surface),
    ('relleno', c.soft),
  ])
    ('texto de apoyo sobre $name', c.inkMuted, back, 4.5),
  ('texto de apoyo sobre el cielo', c.onSkyMuted, c.sky, 4.5),
  ('texto de apoyo sobre cielo suave', c.onSkyMuted, c.skySoft, 4.5),
  for (final (name, back) in [
    ('página', c.page),
    ('grupo', c.group),
    ('hoja', c.surface),
    ('cielo', c.sky),
  ])
    ('borde de control sobre $name', c.lineStrong, back, 3),
  ('texto del botón', c.onAction, c.action, 4.5),
  for (final (name, back) in [
    ('página', c.page),
    ('hoja', c.surface),
    ('relleno', c.soft),
    ('cielo', c.sky),
  ])
    ('acción como texto sobre $name', c.action, back, 4.5),
  ('texto sobre el sol', c.onSun, c.sun, 4.5),
  ('sol como texto sobre página', c.sunInk, c.page, 4.5),
  ('sol como texto sobre cielo', c.sunInk, c.sky, 4.5),
  ('texto sobre la tierra', c.onGround, c.ground, 4.5),
  ('tierra contra el cielo', c.ground, c.sky, 3),
  for (final (name, ink, soft) in [
    ('ingreso', c.income, c.incomeSoft),
    ('traslado', c.transfer, c.transferSoft),
    ('advertencia', c.warning, c.warningSoft),
    ('negocio', c.business, c.businessSoft),
    ('peligro', c.danger, c.dangerSoft),
    ('peligro (texto)', c.dangerInk, c.dangerSoft),
  ]) ...[
    ('$name sobre su fondo', ink, soft, 4.5),
    ('$name sobre página', ink, c.page, 4.5),
    ('$name sobre hoja', ink, c.surface, 4.5),
    ('tinta sobre fondo de $name', c.ink, soft, 4.5),
  ],
  // Las barras: lo lleno contra lo que falta, en la página y en el cielo.
  for (final (name, fill) in [
    ('avance', c.terraces.first),
    ('casi en el tope', c.warningFill),
    ('se pasó', c.danger),
  ])
    for (final (where, track) in [
      ('en la página', c.softPressed),
      ('en el cielo', c.skySoft),
    ])
      ('barra de $name $where', fill, track, 3),
  ('ingreso sobre cielo', c.income, c.sky, 4.5),
  ('peligro sobre cielo', c.danger, c.sky, 4.5),
  ('texto del botón de peligro', c.onDanger, c.danger, 4.5),
  for (final h in Hue.values)
    ('categoría ${h.name}', c.hue(h).ink, c.hue(h).fill, 4.5),
];

void main() {
  for (final (theme, colors) in [
    ('día', AppColors.light),
    ('noche', AppColors.dark),
  ]) {
    group('Contraste de $theme', () {
      for (final (name, front, back, min) in _pairs(colors)) {
        test(name, () {
          expect(contrast(front, back), greaterThanOrEqualTo(min));
        });
      }
    });
  }

  test('las iniciales se leen en el color de cada banco', () {
    for (final t in InstitutionColors.all) {
      expect(contrast(t.ink, t.fill), greaterThanOrEqualTo(4.5));
    }
  });

  test('el valor se lee sobre el color de cada billete', () {
    for (final b in Banknote.all) {
      expect(
        contrast(const Color(0xFFFFFFFF), b.color),
        greaterThanOrEqualTo(4.5),
        reason: '${b.value}',
      );
    }
  });

  test('el sol se distingue del cielo sin depender solo del tono', () {
    for (final c in [AppColors.light, AppColors.dark]) {
      expect(contrast(c.sun, c.sky), greaterThan(1.5));
    }
  });
}
