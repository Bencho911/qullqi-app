import 'package:flutter/material.dart';

/// Espaciado sobre una grilla de 4. Ningún valor fuera de esta lista.
abstract final class AppSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;

  /// Margen lateral de las pantallas.
  static const double gutter = 20;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// Aire entre secciones de una pantalla.
  static const double section = 36;

  static const EdgeInsets side = EdgeInsets.symmetric(horizontal: gutter);
}

/// Formas. La regla del sistema: **lo redondo se toca, lo recto se lee**.
///
/// - Botones, chips, íconos de fila y selectores son círculos o cápsulas.
/// - Barras, gráficos y bandas de color tienen esquinas rectas.
/// - Solo los objetos que se arrastran o se sostienen (hojas, tarjetas de
///   banco) llevan esquina curva.
abstract final class AppRadius {
  static const double object = 18;
  static const double sheet = 28;

  /// La hoja flotante de iOS sigue la curva de la pantalla.
  static const double floatingSheet = 36;

  static const BorderRadius objectAll = BorderRadius.all(
    Radius.circular(object),
  );
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(sheet),
  );
  static const BorderRadius floatingSheetAll = BorderRadius.all(
    Radius.circular(floatingSheet),
  );
  static const BorderRadius pill = BorderRadius.all(Radius.circular(999));
}

/// Tamaños de interacción y de íconos.
abstract final class AppSize {
  /// Área táctil mínima (iOS 44, Android 48: usamos la mayor).
  static const double touch = 48;

  /// Alto del botón principal.
  static const double button = 54;

  /// Alto visible de chips y botones pequeños (el área táctil sigue en 48).
  static const double chip = 40;

  static const double icon = 22;
  static const double iconSm = 18;
  static const double iconLg = 26;

  /// Círculo al inicio de una fila.
  static const double leading = 42;

  /// Alto mínimo de una fila.
  static const double row = 64;

  /// Ancho máximo del contenido en tabletas y en horizontal.
  static const double contentMax = 640;

  /// Con menos alto que esto no cabe todo apilado.
  static const double shortScreen = 480;
}

/// `true` en un teléfono acostado: sobra ancho y falta alto, así que lo que
/// iba arriba y abajo va lado a lado.
bool isShortLandscape(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.height < AppSize.shortScreen && size.width > size.height;
}

/// `true` con texto del sistema grande (≥ 130 %): las filas pasan el monto y
/// las acciones a su propia línea para no partir palabras.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) >= 13;

/// Movimiento: corto, con causa y siempre interrumpible.
abstract final class AppMotion {
  /// Respuesta al dedo.
  static const Duration press = Duration(milliseconds: 100);

  /// Cambios de color o de texto.
  static const Duration fast = Duration(milliseconds: 150);

  /// Selectores, avisos y elementos que cambian de lugar.
  static const Duration standard = Duration(milliseconds: 240);

  /// Abrir una tarea encima de lo demás, y cerrarla.
  static const Duration task = Duration(milliseconds: 320);
  static const Duration taskOut = Duration(milliseconds: 200);

  /// Entradas de una sola vez (gráficos, resultados).
  static const Duration reveal = Duration(milliseconds: 520);

  /// Conteo de cifras cuando cambian.
  static const Duration count = Duration(milliseconds: 600);

  /// Un ciclo del esqueleto de carga.
  static const Duration pulse = Duration(milliseconds: 900);

  /// Entrar o responder: arranca rápido.
  static const Curve enter = Cubic(0.23, 1, 0.32, 1);

  /// Moverse por la pantalla.
  static const Curve move = Cubic(0.77, 0, 0.175, 1);

  /// Resorte sin rebote para lo que se suelta con el dedo.
  static final SpringDescription settle =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 380),
      );

  /// Resorte con un rebote leve: solo para celebrar.
  static final SpringDescription celebrate =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 560),
        bounce: 0.28,
      );

  /// `true` cuando la persona pidió reducir el movimiento en el sistema.
  ///
  /// La preferencia de iOS llega por otra bandera que Flutter no une con esta:
  /// lo hace `MotionScope` en la raíz de la app.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Duración efectiva: cero si se reduce el movimiento.
  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

/// Diferencias entre plataformas. La marca es una sola; cambian las
/// costumbres: barra de pestañas, hojas, interruptores e íconos de volver.
extension AppPlatformX on BuildContext {
  bool get isApple => switch (Theme.of(this).platform) {
    TargetPlatform.iOS || TargetPlatform.macOS => true,
    _ => false,
  };
}
