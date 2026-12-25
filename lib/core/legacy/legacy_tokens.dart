import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

// PROVISIONAL: nombres del sistema anterior mientras se migran las pantallas.
// No usar en código nuevo. Esta carpeta se borra al terminar.

extension LegacyColors on AppColors {
  Color get background => page;
  Color get surfaceMuted => soft;
  Color get surfaceSunken => softPressed;
  Color get outline => line;
  Color get outlineStrong => lineStrong;
  Color get inkSubtle => inkMuted;
  Color get primary => action;
  Color get onPrimary => onAction;
  Color get primaryContainer => soft;
  Color get onPrimaryContainer => ink;
  Color get hero => sky;
  Color get onHero => ink;
  Color get onHeroMuted => onSkyMuted;
  Color get heroAccent => terraces.first;
  Color get transferContainer => transferSoft;
  Color get warningContainer => warningSoft;
  Color get dangerContainer => dangerSoft;
  Color get onDangerContainer => dangerInk;
  Color get businessContainer => businessSoft;
}

abstract final class LegacyRadius {
  static const double chip = 8;
  static const double control = 14;
  static const double card = 18;
  static const BorderRadius controlAll = BorderRadius.all(
    Radius.circular(control),
  );
  static const BorderRadius cardAll = BorderRadius.all(Radius.circular(card));
}

abstract final class LegacySize {
  static const double control = 52;
  static const double avatarSm = 36;
  static const double avatarLg = 56;
  static const double rowAmount = 64;
}

abstract final class LegacyMotion {
  static const Duration emphasized = Duration(milliseconds: 320);
  static const Curve standardCurve = AppMotion.enter;
  static const Curve emphasizedCurve = AppMotion.enter;
}

abstract final class LegacyType {
  static const TextStyle subtitle = AppTypography.strong;
  static const TextStyle caption = AppTypography.small;
}
