import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/institution_colors.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Piezas que comparten "Conectar un banco" y "Conectar tus inversiones":
/// elegir, entender el permiso, esperar y ver el resultado.

/// Un banco o fondo para elegir.
class SourceRow extends StatelessWidget {
  const SourceRow({
    required this.name,
    required this.badge,
    required this.detail,
    required this.onTap,
    super.key,
    this.tag,
  });

  final String name;
  final String badge;

  /// Qué se puede conectar de ahí ("Ahorros y tarjetas").
  final String detail;

  /// Estado, si ya hay algo de ahí en Inti.
  final Tag? tag;

  /// `null` si no hay nada más que conectar de ahí.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => RowTile(
    leading: LeadingText(badge, tint: InstitutionColors.of(badge)),
    title: name,
    subtitle: detail,
    tags: [?tag],
    onTap: onTap,
  );
}

/// El permiso en tres datos: qué ve Inti, qué no puede hacer y cómo se quita.
class PermissionFacts extends StatelessWidget {
  const PermissionFacts({
    required this.sees,
    required this.cannot,
    required this.revoke,
    super.key,
  });

  final String sees;
  final String cannot;
  final String revoke;

  @override
  Widget build(BuildContext context) => RowGroup(
    children: [
      RowTile(
        leading: const LeadingIcon(AppIcons.show),
        title: 'Qué ve Inti',
        subtitle: sees,
      ),
      RowTile(
        leading: const LeadingIcon(AppIcons.lock),
        title: 'Qué no puede hacer',
        subtitle: cannot,
      ),
      RowTile(
        leading: const LeadingIcon(AppIcons.disconnect),
        title: 'Cómo se quita',
        subtitle: revoke,
      ),
    ],
  );
}

/// La autorización, con la forma de ver qué se guarda antes de aceptar.
class ConsentField extends StatelessWidget {
  const ConsentField({
    required this.source,
    required this.value,
    required this.onChanged,
    super.key,
    this.error,
  });

  /// De quién es la información ("Bancolombia").
  final String source;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      CheckTile(
        value: value,
        onChanged: onChanged,
        error: error,
        // El cuadro de la casilla queda alineado con lo demás.
        padding: const EdgeInsets.only(
          left: AppSpace.xxs,
          right: AppSpace.gutter,
        ),
        label:
            'Autorizo a Inti a consultar mi información financiera en '
            '$source, según las leyes 1266 de 2008 y 1581 de 2012.',
      ),
      Padding(
        // El texto queda alineado con el de la casilla.
        padding: const EdgeInsets.only(left: AppSize.touch - AppSpace.xxs),
        child: AppButton.text(
          label: 'Ver qué guardamos',
          onPressed: () => context.push(Routes.myData),
        ),
      ),
    ],
  );
}

/// Espera sin salida a medias: el banco está respondiendo.
class ConnectWait extends StatelessWidget {
  const ConnectWait({required this.source, super.key});

  final String source;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: BusyView(
        title: 'Conectando con $source',
        message: 'Puede tardar unos segundos.',
      ),
    ),
  );
}

/// Cómo salió, a pantalla completa.
class ConnectOutcome extends StatelessWidget {
  const ConnectOutcome({required this.state, super.key});

  final StateView state;

  @override
  Widget build(BuildContext context) => AppPage.sky(
    title: state.title,
    modal: true,
    header: const SizedBox.shrink(),
    children: [state],
  );
}

/// Dice en voz alta que el paso cambió: en pantalla se ve, pero el lector no
/// se entera solo.
void announceStep(BuildContext context, String message) => unawaited(
  SemanticsService.sendAnnouncement(
    View.of(context),
    message,
    Directionality.of(context),
  ),
);
