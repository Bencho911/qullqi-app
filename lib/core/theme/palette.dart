import 'dart:ui' show Color;

/// Colores en bruto. Solo los usa `app_colors.dart`: las pantallas leen los
/// roles de `AppColors`, nunca estos valores.
///
/// El nombre es tono + claridad aproximada (0 negro, 100 blanco), así que no
/// miente cuando el mismo valor cumple papeles distintos de día y de noche.
abstract final class Palette {
  // Laguna: la tinta, las acciones y la tierra del paisaje.
  static const laguna05 = Color(0xFF07151A);
  static const laguna09 = Color(0xFF0A1C22);
  static const laguna14 = Color(0xFF11292F);
  static const laguna15 = Color(0xFF0E2B33);
  static const laguna17 = Color(0xFF0B2E36);
  static const laguna19 = Color(0xFF17343C);
  static const laguna21 = Color(0xFF173A44);
  static const laguna23 = Color(0xFF1F3D46);
  static const laguna26 = Color(0xFF0B4650);
  static const laguna27 = Color(0xFF214650);
  static const laguna34 = Color(0xFF3A565E);
  static const laguna37 = Color(0xFF2C5E65);
  static const laguna39 = Color(0xFF456067);
  static const laguna49 = Color(0xFF2F7F83);
  static const laguna50 = Color(0xFF477F83);
  static const laguna54 = Color(0xFF6B858C);
  static const laguna58 = Color(0xFF4C9896);
  static const laguna61 = Color(0xFF7D989F);
  static const laguna66 = Color(0xFF6FA9A8);
  static const laguna69 = Color(0xFF76B3AC);
  static const laguna75 = Color(0xFFA6BDC0);
  static const laguna76 = Color(0xFFA9C0C4);

  // Cielo: el fondo de la cifra que importa en cada pantalla.
  static const cielo86 = Color(0xFFBBD9DF);
  static const cielo89 = Color(0xFFD5E3E6);
  static const cielo90 = Color(0xFFCFE6EA);
  static const cielo91 = Color(0xFFD8E3E6);
  static const cielo94 = Color(0xFFE7F0F2);
  static const cielo96 = Color(0xFFEEF4F5);
  static const cielo97 = Color(0xFFEFF6F5);
  static const white = Color(0xFFFFFFFF);

  // Sol: un solo elemento por pantalla.
  static const sol35 = Color(0xFF8F4300);
  static const sol70 = Color(0xFFFF8A1E);
  static const sol73 = Color(0xFFFF9A33);
  static const sol80 = Color(0xFFFFB968);

  // Colores de los billetes colombianos, oscurecidos para llevar texto
  // blanco: 2.000 azul, 5.000 café, 10.000 rojo, 20.000 naranja, 50.000
  // morado y 100.000 verde.
  static const billete2 = Color(0xFF2B69AE);
  static const billete5 = Color(0xFF8A6126);
  static const billete10 = Color(0xFFB93A33);
  static const billete20 = Color(0xFFB9560C);
  static const billete50 = Color(0xFF70459B);
  static const billete100 = Color(0xFF2E7A48);

  // Verde.
  static const verde40 = Color(0xFF0F6E45);
  static const verde41 = Color(0xFF1F6B3C);
  static const verde22 = Color(0xFF123B2E);
  static const verde23 = Color(0xFF17392A);
  static const verde78 = Color(0xFF6ED3A2);
  static const verde81 = Color(0xFF8FD6A8);
  static const verde94 = Color(0xFFDDF1E6);
  static const verde95 = Color(0xFFDFF1E4);

  // Azul.
  static const azul37 = Color(0xFF3B51A3);
  static const azul38 = Color(0xFF24589A);
  static const azul20 = Color(0xFF222E55);
  static const azul21 = Color(0xFF1A3352);
  static const azul76 = Color(0xFFAAB9F6);
  static const azul78 = Color(0xFF9CC4F5);
  static const azul93 = Color(0xFFE6EAF8);
  static const azul94 = Color(0xFFE2ECF8);

  // Morado.
  static const morado35 = Color(0xFF653D9B);
  static const morado19 = Color(0xFF31254A);
  static const morado78 = Color(0xFFCFB6F2);
  static const morado93 = Color(0xFFEEE6F7);

  // Achiote: vencido, error, borrar.
  static const achiote34 = Color(0xFF97230F);
  static const achiote41 = Color(0xFFB5301D);
  static const achiote12 = Color(0xFF3A0B04);
  static const achiote19 = Color(0xFF43211C);
  static const achiote72 = Color(0xFFFF8A76);
  static const achiote81 = Color(0xFFFFB3A5);
  static const achiote50 = Color(0xFFB5604F);
  static const achiote65 = Color(0xFFE08B7B);
  static const achiote92 = Color(0xFFFBE3DE);

  // Guayaba (salud) y panela (hogar): solo categorías.
  static const guayaba40 = Color(0xFFA83049);
  static const guayaba20 = Color(0xFF47202A);
  static const guayaba79 = Color(0xFFF7A5B4);
  static const guayaba92 = Color(0xFFFAE4E8);
  static const panela36 = Color(0xFF75501A);
  static const panela20 = Color(0xFF3A2E17);
  static const panela81 = Color(0xFFE6C487);
  static const panela94 = Color(0xFFF6EBD6);

  // Mandarina: avisos y salidas.
  static const mandarina36 = Color(0xFF8A4300);
  static const mandarina38 = Color(0xFF96450A);
  static const mandarina18 = Color(0xFF3D2A12);
  static const mandarina20 = Color(0xFF452813);
  static const mandarina58 = Color(0xFFD1701A);
  static const mandarina81 = Color(0xFFFFB98A);
  static const mandarina83 = Color(0xFFFFC27D);
  static const mandarina93 = Color(0xFFFDE8D5);
  static const mandarina94 = Color(0xFFFFE9CF);
}
