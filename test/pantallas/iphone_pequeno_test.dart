import 'package:flutter/material.dart';

import '../helpers/matrix.dart';

void main() => auditAllScreens(
  on: 'un iPhone de 320 px',
  size: const Size(320, 568),
  platform: TargetPlatform.iOS,
);
