import 'package:flutter/material.dart';

/// Tipografía de Inti: Archivo (Omnibus-Type, Buenos Aires), una sola familia
/// variable con dos ejes, peso y ancho.
///
/// Las cifras grandes van anchas y compactas entre sí para que se lean como
/// un cartel; el texto corrido, en su ancho normal. Todos los tamaños crecen
/// con el texto del sistema: nunca se fija `textScaler`.
///
/// Cada rol fija su interletraje aunque sea cero: si no, hereda el de Material
/// y los textos se alargan.
abstract final class AppTypography {
  static const String family = 'Archivo';

  /// Cifras de ancho fijo: los montos no "bailan" al cambiar y alinean en
  /// columna.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static const List<FontVariation> _wide = [FontVariation('wdth', 114)];
  static const List<FontVariation> _semiWide = [FontVariation('wdth', 107)];

  /// La cifra de la pantalla. Una por pantalla.
  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 50,
    height: 56 / 50,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.7,
    fontVariations: _wide,
    fontFeatures: tabular,
  );

  /// Cifras de resumen y de detalle.
  static const TextStyle figure = TextStyle(
    fontFamily: family,
    fontSize: 30,
    height: 36 / 30,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    fontVariations: _wide,
    fontFeatures: tabular,
  );

  /// Monto en una fila.
  static const TextStyle amount = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    fontVariations: _semiWide,
    fontFeatures: tabular,
  );

  /// Título de pantalla.
  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 27,
    height: 33 / 27,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    fontVariations: _semiWide,
  );

  /// Título de sección.
  static const TextStyle heading = TextStyle(
    fontFamily: family,
    fontSize: 20,
    height: 26 / 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
  );

  /// Nombre de una fila, texto de un botón.
  static const TextStyle strong = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
  );

  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 23 / 16,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  /// Segunda línea de una fila, ayudas.
  static const TextStyle small = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  /// Etiquetas, chips, encabezados de día.
  static const TextStyle label = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// Solo la barra de pestañas y las marcas de un eje.
  static const TextStyle micro = TextStyle(
    fontFamily: family,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// Mapea los roles a [TextTheme] de Material para que los widgets
  /// estándar (diálogos, campos, menús) hereden la misma escala.
  static TextTheme textTheme(Color ink, Color muted) {
    return TextTheme(
      displaySmall: display.copyWith(color: ink),
      headlineMedium: figure.copyWith(color: ink),
      headlineSmall: title.copyWith(color: ink),
      titleLarge: heading.copyWith(color: ink),
      titleMedium: strong.copyWith(color: ink),
      titleSmall: strong.copyWith(color: ink),
      bodyLarge: body.copyWith(color: ink),
      bodyMedium: body.copyWith(color: ink),
      bodySmall: small.copyWith(color: muted),
      labelLarge: strong.copyWith(color: ink),
      labelMedium: label.copyWith(color: ink),
      labelSmall: micro.copyWith(color: muted),
    );
  }
}
