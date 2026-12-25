import 'package:flutter/material.dart';

import '../helpers/matrix.dart';

void main() => auditAllScreens(
  on: 'horizontal',
  size: const Size(844, 390),
  platform: TargetPlatform.iOS,
);
