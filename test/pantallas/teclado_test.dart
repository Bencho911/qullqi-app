import 'package:flutter/material.dart';

import '../helpers/matrix.dart';

void main() {
  auditAllScreens(
    on: '360 × 640 con el teclado abierto',
    size: const Size(360, 640),
    keyboard: 270,
  );
  auditAllScreens(
    on: 'un iPhone con texto al 200 % y el teclado abierto',
    textScale: 2,
    platform: TargetPlatform.iOS,
    keyboard: 336,
  );
}
