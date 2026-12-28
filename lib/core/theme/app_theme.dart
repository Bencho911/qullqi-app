import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/feel/motion_scope.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/focus_ring.dart';

/// Construye el [ThemeData] a partir de los tokens. Es el único lugar donde
/// se decide cómo se ven los widgets de Material.
abstract final class AppTheme {
  static ThemeData light() => _build(AppColors.light, Brightness.light);
  static ThemeData dark() => _build(AppColors.dark, Brightness.dark);

  /// Color de los íconos del sistema (hora, batería) sobre el fondo de la app.
  static SystemUiOverlayStyle overlay(Brightness b) =>
      (b == Brightness.light
              ? SystemUiOverlayStyle.dark
              : SystemUiOverlayStyle.light)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            // Con los tres botones de Android, el sistema pone su velo detrás
            // de ellos: lo que pasa por debajo no se confunde. Con gestos no
            // cambia nada.
            systemNavigationBarContrastEnforced: true,
            // El estilo de Flutter solo oscurece la hora y la batería: los tres
            // botones de Android quedaban blancos sobre blanco.
            systemNavigationBarIconBrightness: b == Brightness.light
                ? Brightness.dark
                : Brightness.light,
          );

  /// Aro del foco del teclado, solo cuando lo hay.
  static WidgetStateProperty<BorderSide?> _focusSide(Color color) =>
      WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused) ? focusRing(color) : null,
      );

  static ThemeData _build(AppColors c, Brightness b) {
    final scheme = ColorScheme(
      brightness: b,
      primary: c.action,
      onPrimary: c.onAction,
      primaryContainer: c.soft,
      onPrimaryContainer: c.ink,
      secondary: c.business,
      onSecondary: c.surface,
      secondaryContainer: c.businessSoft,
      onSecondaryContainer: c.ink,
      tertiary: c.sun,
      onTertiary: c.onSun,
      tertiaryContainer: c.warningSoft,
      onTertiaryContainer: c.ink,
      error: c.danger,
      onError: c.onDanger,
      errorContainer: c.dangerSoft,
      onErrorContainer: c.dangerInk,
      surface: c.surface,
      onSurface: c.ink,
      onSurfaceVariant: c.inkMuted,
      surfaceContainerLowest: c.page,
      surfaceContainerLow: c.group,
      surfaceContainer: c.soft,
      surfaceContainerHigh: c.soft,
      surfaceContainerHighest: c.softPressed,
      outline: c.lineStrong,
      outlineVariant: c.line,
      shadow: c.shadow,
      scrim: c.scrim,
      inverseSurface: c.ink,
      onInverseSurface: c.page,
      inversePrimary: c.sky,
    );
    const shape = StadiumBorder();
    const minButton = Size(AppSize.touch, AppSize.button);
    const buttonPadding = EdgeInsets.symmetric(horizontal: AppSpace.lg);

    /// Subrayado de un campo: el campo es una línea donde se escribe.
    InputBorder underline(Color color, double width) => UnderlineInputBorder(
      borderSide: BorderSide(color: color, width: width),
      borderRadius: BorderRadius.zero,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      fontFamily: AppTypography.family,
      textTheme: AppTypography.textTheme(c.ink, c.inkMuted),
      scaffoldBackgroundColor: c.page,
      canvasColor: c.page,
      dividerColor: c.line,
      // El toque se ve como un cambio de tono, no como una onda decorativa.
      splashFactory: NoSplash.splashFactory,
      highlightColor: c.softPressed.withValues(alpha: 0.7),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      extensions: [c],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: AppPageTransitionsBuilder(
            PredictiveBackPageTransitionsBuilder(),
          ),
          TargetPlatform.iOS: AppPageTransitionsBuilder(
            CupertinoPageTransitionsBuilder(),
          ),
          TargetPlatform.macOS: AppPageTransitionsBuilder(
            CupertinoPageTransitionsBuilder(),
          ),
        },
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) => Icon(
          context.isApple ? AppIcons.backApple : AppIcons.backAndroid,
          size: context.isApple ? AppSize.iconLg : AppSize.icon,
        ),
        closeButtonIconBuilder: (_) =>
            const Icon(AppIcons.close, size: AppSize.icon),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.page,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: AppSpace.xxs,
        titleTextStyle: AppTypography.strong.copyWith(color: c.ink),
        systemOverlayStyle: overlay(b),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: minButton,
          shape: shape,
          elevation: 0,
          backgroundColor: c.action,
          foregroundColor: c.onAction,
          disabledBackgroundColor: c.softPressed,
          disabledForegroundColor: c.inkMuted,
          textStyle: AppTypography.strong,
          padding: buttonPadding,
        ).copyWith(side: _focusSide(c.onAction)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: minButton,
          shape: shape,
          foregroundColor: c.ink,
          side: BorderSide(color: c.lineStrong),
          textStyle: AppTypography.strong,
          padding: buttonPadding,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(AppSize.touch, AppSize.touch),
          shape: shape,
          foregroundColor: c.action,
          textStyle: AppTypography.strong,
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
        ).copyWith(side: _focusSide(c.ink)),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(AppSize.touch, AppSize.touch),
          foregroundColor: c.ink,
          iconSize: AppSize.icon,
        ).copyWith(side: _focusSide(c.ink)),
      ),
      iconTheme: IconThemeData(color: c.ink, size: AppSize.icon),
      inputDecorationTheme: InputDecorationThemeData(
        contentPadding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        hintStyle: AppTypography.heading.copyWith(
          color: c.inkMuted,
          fontWeight: FontWeight.w400,
        ),
        helperStyle: AppTypography.small.copyWith(color: c.inkMuted),
        errorStyle: AppTypography.label.copyWith(color: c.danger),
        helperMaxLines: 4,
        errorMaxLines: 4,
        border: underline(c.lineStrong, 1.5),
        enabledBorder: underline(c.lineStrong, 1.5),
        focusedBorder: underline(c.action, 2.5),
        errorBorder: underline(c.danger, 1.5),
        focusedErrorBorder: underline(c.danger, 2.5),
        disabledBorder: underline(c.line, 1.5),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.action,
        selectionColor: c.sun.withValues(alpha: 0.35),
        selectionHandleColor: c.action,
      ),
      checkboxTheme: CheckboxThemeData(
        side: BorderSide(color: c.lineStrong, width: 1.5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
        fillColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? c.action : Colors.transparent,
        ),
        checkColor: WidgetStatePropertyAll(c.onAction),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onAction : c.lineStrong,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.action : c.soft,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.transparent
              : c.lineStrong,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: c.surface,
        modalBarrierColor: c.scrim,
        dragHandleColor: c.lineStrong,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetTop),
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(maxWidth: AppSize.contentMax),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.objectAll),
        titleTextStyle: AppTypography.heading.copyWith(color: c.ink),
        contentTextStyle: AppTypography.body.copyWith(color: c.inkMuted),
      ),
      datePickerTheme: DatePickerThemeData(
        subHeaderForegroundColor: c.inkMuted,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.ink,
        contentTextStyle: AppTypography.strong.copyWith(color: c.page),
        actionTextColor: c.page,
        closeIconColor: c.page,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.objectAll),
        insetPadding: const EdgeInsets.all(AppSpace.md),
        elevation: 0,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.action,
        linearTrackColor: c.softPressed,
        circularTrackColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: c.ink, borderRadius: AppRadius.pill),
        textStyle: AppTypography.small.copyWith(color: c.page),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: c.danger,
        textColor: c.onDanger,
        textStyle: AppTypography.micro,
      ),
    );
  }
}

/// Acceso corto a los tokens desde cualquier widget.
extension AppThemeX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
  TextTheme get text => Theme.of(this).textTheme;
}
