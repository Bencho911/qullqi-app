import 'package:flutter/material.dart';

import '../helpers/matrix.dart';

void main() => auditAllScreens(
  on: '320 px con texto al 200 %',
  size: const Size(320, 640),
  textScale: 2,
);
