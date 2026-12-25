import 'package:flutter/material.dart';

import '../helpers/matrix.dart';

void main() => auditAllScreens(
  on: 'un iPhone de noche',
  size: const Size(390, 2600),
  mode: ThemeMode.dark,
  platform: TargetPlatform.iOS,
  contrast: true,
);
