import 'package:flutter/material.dart';

import '../helpers/matrix.dart';

void main() => auditAllScreens(
  on: 'un iPhone con texto en negrita',
  size: const Size(375, 812),
  platform: TargetPlatform.iOS,
  boldText: true,
);
