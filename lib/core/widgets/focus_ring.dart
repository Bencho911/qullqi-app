import 'package:flutter/painting.dart';

/// El foco del teclado: un aro de 2 puntos por dentro de la forma, en tinta
/// plena o en el color del texto si el control va relleno. Se distingue sobre
/// cualquier fondo (WCAG 2.4.7 y 1.4.11).
BorderSide focusRing(Color color) =>
    BorderSide(color: color, width: 2, strokeAlign: -2);
