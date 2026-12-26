import 'package:flutter/material.dart';

import 'package:inti/core/theme/palette.dart';

/// Tonos para categorías. Son los colores de los billetes colombianos: todo
/// el mundo en Colombia los distingue sin leer.
enum Hue { neutral, blue, ochre, red, orange, violet, green }

/// Un color con su fondo suave.
@immutable
class Tint {
  const Tint(this.ink, this.fill);

  Tint.lerp(Tint a, Tint b, double t)
    : ink = Color.lerp(a.ink, b.ink, t)!,
      fill = Color.lerp(a.fill, b.fill, t)!;

  /// Ícono o texto. Cumple 4,5:1 sobre [fill].
  final Color ink;
  final Color fill;

  @override
  bool operator ==(Object other) =>
      other is Tint && other.ink == ink && other.fill == fill;

  @override
  int get hashCode => Object.hash(ink, fill);
}

/// Roles de color de Inti (dirección "Terrazas").
///
/// El tema claro es el día y el oscuro es la noche del mismo paisaje: cielo,
/// tierra y un solo sol. Reglas de uso:
///
/// - [sky] es el fondo de la cifra más importante de la pantalla.
/// - [sun] aparece una vez por pantalla y marca dónde estás: nunca es un
///   botón ni una alerta.
/// - [action] es lo que se toca.
/// - Un estado (vencido, por revisar, del negocio) siempre lleva texto o
///   ícono además del color.
///
/// Los contrastes se comprueban en `test/core/theme/contrast_test.dart`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.page,
    required this.group,
    required this.surface,
    required this.soft,
    required this.softPressed,
    required this.line,
    required this.lineStrong,
    required this.ink,
    required this.inkMuted,
    required this.sky,
    required this.skySoft,
    required this.onSkyMuted,
    required this.action,
    required this.onAction,
    required this.sun,
    required this.onSun,
    required this.sunInk,
    required this.ground,
    required this.onGround,
    required this.terraces,
    required this.income,
    required this.incomeSoft,
    required this.transfer,
    required this.transferSoft,
    required this.warning,
    required this.warningSoft,
    required this.warningFill,
    required this.danger,
    required this.onDanger,
    required this.dangerInk,
    required this.dangerSoft,
    required this.deficit,
    required this.business,
    required this.businessSoft,
    required this.hues,
    required this.scrim,
    required this.shadow,
  });

  /// Fondo de las pantallas.
  final Color page;

  /// Fondo agrupado: separa bloques de ajustes sin usar tarjetas.
  final Color group;

  /// Hojas, menús y tarjetas de objeto (una cuenta, una tarjeta).
  final Color surface;

  /// Relleno suave de lo que se toca sin ser la acción principal.
  final Color soft;

  /// [soft] presionado, esqueletos y rieles.
  final Color softPressed;

  /// Separadores.
  final Color line;

  /// Borde de controles (campos, casillas). Cumple 3:1.
  final Color lineStrong;

  final Color ink;
  final Color inkMuted;

  /// Fondo de la cifra que importa.
  final Color sky;

  /// Relleno suave sobre [sky].
  final Color skySoft;

  /// Texto secundario sobre [sky].
  final Color onSkyMuted;

  /// Botones, selección y enlaces.
  final Color action;
  final Color onAction;

  /// El sol: un solo punto de luz por pantalla.
  final Color sun;
  final Color onSun;

  /// El sol cuando tiene que ser texto.
  final Color sunInk;

  /// La tierra: lo que es tuyo después de pagar.
  final Color ground;
  final Color onGround;

  /// Terrazas: la plata que ya tiene destino. Se alternan para que cada
  /// pago se distinga del vecino.
  final List<Color> terraces;

  /// Plata que entra. Los gastos van en tinta: el rojo queda para lo vencido.
  final Color income;
  final Color incomeSoft;

  /// Traslados entre cuentas propias.
  final Color transfer;
  final Color transferSoft;

  final Color warning;
  final Color warningSoft;

  /// Barras que se acercan a su límite.
  final Color warningFill;

  final Color danger;
  final Color onDanger;

  /// Texto sobre [dangerSoft].
  final Color dangerInk;
  final Color dangerSoft;

  /// Lo que falta, dibujado. Más suave que [danger]: informa, no regaña.
  final Color deficit;

  /// Lo del negocio.
  final Color business;
  final Color businessSoft;

  /// Tintas de categoría, en el orden de [Hue].
  final List<Tint> hues;

  final Color scrim;
  final Color shadow;

  Tint hue(Hue h) => hues[h.index];

  /// Día.
  static const light = AppColors(
    page: Palette.white,
    group: Palette.cielo96,
    surface: Palette.white,
    soft: Palette.cielo94,
    softPressed: Palette.cielo89,
    line: Palette.cielo91,
    lineStrong: Palette.laguna54,
    ink: Palette.laguna17,
    inkMuted: Palette.laguna39,
    sky: Palette.cielo90,
    skySoft: Palette.cielo86,
    onSkyMuted: Palette.laguna34,
    action: Palette.laguna26,
    onAction: Palette.white,
    sun: Palette.sol70,
    onSun: Palette.laguna17,
    sunInk: Palette.sol35,
    ground: Palette.laguna26,
    onGround: Palette.white,
    terraces: [Palette.laguna49, Palette.laguna58, Palette.laguna69],
    income: Palette.verde40,
    incomeSoft: Palette.verde94,
    transfer: Palette.azul37,
    transferSoft: Palette.azul93,
    warning: Palette.mandarina36,
    warningSoft: Palette.mandarina94,
    warningFill: Palette.mandarina50,
    danger: Palette.achiote41,
    onDanger: Palette.white,
    dangerInk: Palette.achiote34,
    dangerSoft: Palette.achiote92,
    deficit: Palette.achiote65,
    business: Palette.morado35,
    businessSoft: Palette.morado93,
    hues: [
      Tint(Palette.laguna39, Palette.cielo94),
      Tint(Palette.azul38, Palette.azul94),
      Tint(Palette.panela36, Palette.panela94),
      Tint(Palette.guayaba40, Palette.guayaba92),
      Tint(Palette.mandarina38, Palette.mandarina93),
      Tint(Palette.morado35, Palette.morado93),
      Tint(Palette.verde41, Palette.verde95),
    ],
    scrim: Color(0x8007151A),
    shadow: Color(0x290B2E36),
  );

  /// Noche.
  static const dark = AppColors(
    page: Palette.laguna09,
    group: Palette.laguna05,
    surface: Palette.laguna14,
    soft: Palette.laguna19,
    softPressed: Palette.laguna27,
    line: Palette.laguna23,
    lineStrong: Palette.laguna61,
    ink: Palette.cielo97,
    inkMuted: Palette.laguna75,
    sky: Palette.laguna15,
    skySoft: Palette.laguna21,
    onSkyMuted: Palette.laguna76,
    action: Palette.cielo90,
    onAction: Palette.laguna17,
    sun: Palette.sol73,
    onSun: Palette.laguna17,
    sunInk: Palette.sol80,
    ground: Palette.cielo90,
    onGround: Palette.laguna17,
    terraces: [Palette.laguna66, Palette.laguna50, Palette.laguna37],
    income: Palette.verde78,
    incomeSoft: Palette.verde22,
    transfer: Palette.azul76,
    transferSoft: Palette.azul20,
    warning: Palette.mandarina83,
    warningSoft: Palette.mandarina18,
    warningFill: Palette.mandarina83,
    danger: Palette.achiote72,
    onDanger: Palette.achiote12,
    dangerInk: Palette.achiote81,
    dangerSoft: Palette.achiote19,
    deficit: Palette.achiote50,
    business: Palette.morado78,
    businessSoft: Palette.morado19,
    hues: [
      Tint(Palette.laguna75, Palette.laguna19),
      Tint(Palette.azul78, Palette.azul21),
      Tint(Palette.panela81, Palette.panela20),
      Tint(Palette.guayaba79, Palette.guayaba20),
      Tint(Palette.mandarina81, Palette.mandarina20),
      Tint(Palette.morado78, Palette.morado19),
      Tint(Palette.verde81, Palette.verde23),
    ],
    scrim: Color(0xA6000000),
    shadow: Color(0x80000000),
  );

  @override
  AppColors copyWith({Color? page, Color? action}) => AppColors(
    page: page ?? this.page,
    group: group,
    surface: surface,
    soft: soft,
    softPressed: softPressed,
    line: line,
    lineStrong: lineStrong,
    ink: ink,
    inkMuted: inkMuted,
    sky: sky,
    skySoft: skySoft,
    onSkyMuted: onSkyMuted,
    action: action ?? this.action,
    onAction: onAction,
    sun: sun,
    onSun: onSun,
    sunInk: sunInk,
    ground: ground,
    onGround: onGround,
    terraces: terraces,
    income: income,
    incomeSoft: incomeSoft,
    transfer: transfer,
    transferSoft: transferSoft,
    warning: warning,
    warningSoft: warningSoft,
    warningFill: warningFill,
    danger: danger,
    onDanger: onDanger,
    dangerInk: dangerInk,
    dangerSoft: dangerSoft,
    deficit: deficit,
    business: business,
    businessSoft: businessSoft,
    hues: hues,
    scrim: scrim,
    shadow: shadow,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      page: l(page, other.page),
      group: l(group, other.group),
      surface: l(surface, other.surface),
      soft: l(soft, other.soft),
      softPressed: l(softPressed, other.softPressed),
      line: l(line, other.line),
      lineStrong: l(lineStrong, other.lineStrong),
      ink: l(ink, other.ink),
      inkMuted: l(inkMuted, other.inkMuted),
      sky: l(sky, other.sky),
      skySoft: l(skySoft, other.skySoft),
      onSkyMuted: l(onSkyMuted, other.onSkyMuted),
      action: l(action, other.action),
      onAction: l(onAction, other.onAction),
      sun: l(sun, other.sun),
      onSun: l(onSun, other.onSun),
      sunInk: l(sunInk, other.sunInk),
      ground: l(ground, other.ground),
      onGround: l(onGround, other.onGround),
      terraces: [
        for (final (i, c) in terraces.indexed) l(c, other.terraces[i]),
      ],
      income: l(income, other.income),
      incomeSoft: l(incomeSoft, other.incomeSoft),
      transfer: l(transfer, other.transfer),
      transferSoft: l(transferSoft, other.transferSoft),
      warning: l(warning, other.warning),
      warningSoft: l(warningSoft, other.warningSoft),
      warningFill: l(warningFill, other.warningFill),
      danger: l(danger, other.danger),
      onDanger: l(onDanger, other.onDanger),
      dangerInk: l(dangerInk, other.dangerInk),
      dangerSoft: l(dangerSoft, other.dangerSoft),
      deficit: l(deficit, other.deficit),
      business: l(business, other.business),
      businessSoft: l(businessSoft, other.businessSoft),
      hues: [for (final (i, h) in hues.indexed) Tint.lerp(h, other.hues[i], t)],
      scrim: l(scrim, other.scrim),
      shadow: l(shadow, other.shadow),
    );
  }
}
