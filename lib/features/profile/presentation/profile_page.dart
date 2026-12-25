import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/profile/domain/app_info.dart';
import 'package:inti/features/profile/presentation/account_actions.dart';
import 'package:inti/features/profile/presentation/widgets/appearance_picker.dart';
import 'package:inti/features/profile/presentation/widgets/business_tile.dart';
import 'package:inti/features/profile/presentation/widgets/settings_block.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';

/// Perfil: tu cuenta de Inti y los ajustes de la app. Las herramientas de la
/// plata viven en su pestaña.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(String route) => unawaited(context.push(route));
    return AppPage(
      title: 'Tu perfil',
      grouped: true,
      children: [
        _Identity(onTap: () => open(Routes.editProfile)),
        SettingsBlock(
          title: 'Seguridad',
          children: [
            const _BiometricsTile(),
            RowTile(
              leading: const LeadingIcon(AppIcons.pin),
              title: 'Cambiar PIN',
              onTap: () => open(Routes.changePin),
            ),
            RowTile(
              leading: const LeadingIcon(AppIcons.devices),
              title: 'Dispositivos con tu cuenta',
              onTap: () => open(Routes.devices),
            ),
          ],
        ),
        SettingsBlock(
          title: 'Ajustes de la app',
          children: [
            _NoticesTile(onTap: () => open(Routes.notificationSettings)),
            const AppearancePicker(),
            SwitchTile(
              leading: const LeadingIcon(AppIcons.vibration),
              title: 'Vibración',
              subtitle: 'Un toque leve al elegir, guardar o si algo falla.',
              value: ref.watch(hapticsEnabledProvider),
              onChanged: (on) => unawaited(
                ref.read(hapticsEnabledProvider.notifier).set(on: on),
              ),
            ),
            SwitchTile(
              leading: const LeadingIcon(AppIcons.show),
              title: 'Mostrar montos en los widgets',
              subtitle:
                  'Si lo apagas, en la pantalla de inicio del teléfono no se '
                  'ven tus cifras.',
              value: ref.watch(widgetAmountsProvider),
              onChanged: (on) => unawaited(
                ref.read(widgetAmountsProvider.notifier).set(show: on),
              ),
            ),
          ],
        ),
        const SettingsBlock(title: 'Tu negocio', children: [BusinessTile()]),
        SettingsBlock(
          title: 'Ayuda y privacidad',
          children: [
            const _HelpTile(),
            RowTile(
              leading: const LeadingIcon(AppIcons.shield),
              title: 'Tu información en Inti',
              subtitle:
                  'Mira qué guardamos, saca una copia o elimina tu cuenta.',
              onTap: () => open(Routes.myData),
            ),
          ],
        ),
        SettingsBlock(
          children: [
            RowTile(
              leading: const LeadingIcon(AppIcons.signOut),
              title: 'Cerrar sesión',
              showChevron: false,
              onTap: () => unawaited(signOutFlow(context, ref)),
            ),
          ],
        ),
        if (kDebugMode)
          SettingsBlock(
            title: 'Desarrollo',
            children: [
              RowTile(
                leading: const LeadingIcon(AppIcons.palette),
                title: 'Sistema de diseño',
                onTap: () => open(Routes.gallery),
              ),
            ],
          ),
        const _Version(),
      ],
    );
  }
}

/// Quién eres. Tocarlo cambia el nombre o el celular.
class _Identity extends ConsumerWidget {
  const _Identity({required this.onTap});

  final VoidCallback onTap;

  static const double _photo = 56;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return BleedBox(
      color: context.colors.page,
      child: Material(
        type: MaterialType.transparency,
        child: RowTile(
          leading: LeadingText(user.initials, size: _photo),
          title: user.fullName,
          titleMaxLines: 3,
          subtitle: '${breakableEmail(user.email)}\n${user.phone}',
          semanticLabel:
              '${user.fullName}. ${user.email}. ${user.phone}. '
              'Cambiar nombre o celular',
          onTap: onTap,
        ),
      ),
    );
  }
}

class _BiometricsTile extends ConsumerWidget {
  const _BiometricsTile();

  Future<void> _set(BuildContext context, WidgetRef ref, bool on) async {
    final pref = ref.read(biometricsEnabledProvider.notifier);
    if (!on) {
      await pref.set(enabled: false);
      return;
    }
    final sensor = biometricsName(context);
    final identity = ref.read(identityVerifierProvider);
    void explain(String message) =>
        showToast(context, message, kind: ToastKind.info);
    if (!await identity.hasBiometrics()) {
      if (!context.mounted) return;
      return explain(
        'Este teléfono no tiene $sensor. Actívalo primero en sus ajustes.',
      );
    }
    if (await identity.verifyBiometrics('Confirma para entrar con $sensor')) {
      await pref.set(enabled: true);
    } else if (context.mounted) {
      explain('No pudimos reconocerte. Sigues entrando con tu PIN.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchTile(
    leading: const LeadingIcon(AppIcons.biometrics),
    title: 'Entrar con ${biometricsName(context)}',
    subtitle: 'También sirve para confirmar cuando mueves plata.',
    value: ref.watch(biometricsEnabledProvider),
    onChanged: (on) => unawaited(_set(context, ref, on)),
  );
}

class _NoticesTile extends ConsumerWidget {
  const _NoticesTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kinds = noticeKindsFor(
      hasBusiness: ref.watch(currentUserProvider).hasBusiness,
    );
    final on = ref.watch(noticePrefsProvider).where(kinds.contains).length;
    final phone = ref.watch(pushPrefsProvider).enabled;
    return RowTile(
      leading: const LeadingIcon(AppIcons.bell),
      title: 'Avisos',
      subtitle:
          '$on de ${kinds.length} encendidos. '
          '${phone ? 'También llegan al teléfono.' : 'Solo en la campana.'}',
      onTap: onTap,
    );
  }
}

/// Copia el correo de ayuda: se ve cuál es y sirve con cualquier app de correo.
class _HelpTile extends StatelessWidget {
  const _HelpTile();

  @override
  Widget build(BuildContext context) => RowTile(
    leading: const LeadingIcon(AppIcons.mail),
    title: 'Escríbenos',
    subtitle: supportEmail,
    trailing: ExcludeSemantics(
      child: Icon(
        AppIcons.copy,
        size: AppSize.iconSm,
        color: context.colors.inkMuted,
      ),
    ),
    showChevron: false,
    semanticLabel: 'Escríbenos a $supportEmail. Copiar el correo',
    onTap: () async {
      await Clipboard.setData(const ClipboardData(text: supportEmail));
      if (context.mounted) showToast(context, 'Copiamos $supportEmail');
    },
  );
}

class _Version extends StatelessWidget {
  const _Version();

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(top: AppSpace.xl),
    child: Text(
      'Inti $appVersion. Hecho en Colombia.',
      textAlign: TextAlign.center,
      style: AppTypography.small.copyWith(color: context.colors.inkMuted),
    ),
  );
}
