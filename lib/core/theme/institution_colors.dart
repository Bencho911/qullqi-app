import 'package:flutter/painting.dart';

import 'package:inti/core/theme/app_colors.dart';

/// Color con que la gente reconoce cada entidad, por la abreviatura que ya usa
/// la app ("BC", "NQ"). Solo se usa en su círculo, nunca como color de la
/// interfaz. Los tonos van ajustados para que las iniciales se lean (4,5:1).
///
/// Las entidades que no están aquí usan el círculo neutro.
abstract final class InstitutionColors {
  static const Color _white = Color(0xFFFFFFFF);

  static const Map<String, Tint> _byBadge = {
    'BC': Tint(Color(0xFF2C2A29), Color(0xFFFDDA24)),
    'NQ': Tint(_white, Color(0xFFD1007A)),
    'DV': Tint(_white, Color(0xFFD9121B)),
    'DP': Tint(_white, Color(0xFFB40F17)),
    'BB': Tint(_white, Color(0xFF0A3A8F)),
    'BV': Tint(_white, Color(0xFF0B4C9C)),
    'NU': Tint(_white, Color(0xFF820AD1)),
    'LB': Tint(Color(0xFF1C1D3A), Color(0xFFC7F600)),
    'SC': Tint(_white, Color(0xFFD70F17)),
    'BO': Tint(_white, Color(0xFF00679F)),
    'CS': Tint(_white, Color(0xFF00569D)),
    'RP': Tint(Color(0xFF2A0A02), Color(0xFFFF5A36)),
  };

  /// `null` si no hay un color conocido.
  static Tint? of(String? badge) => _byBadge[badge];

  static Iterable<Tint> get all => _byBadge.values;
}
