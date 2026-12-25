import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/profile/data/devices_repository.dart';
import 'package:inti/features/profile/presentation/widgets/settings_block.dart';

/// Dónde está abierta tu cuenta de Inti y qué hacer si no reconoces alguno.
class DevicesPage extends ConsumerStatefulWidget {
  const DevicesPage({super.key});

  @override
  ConsumerState<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends ConsumerState<DevicesPage> with BusyAction {
  Future<void> _closeOthers(List<SignedDevice> others) async {
    final names = others.length == 1
        ? 'En ${others.single.name}'
        : 'En esos ${others.length} dispositivos';
    final ok = await confirmDestructive(
      context,
      title: '¿Cerrar sesión en los demás?',
      message:
          '$names habrá que entrar otra vez con tu correo y tu contraseña. '
          'Este teléfono sigue con tu sesión abierta.',
      confirmLabel: 'Cerrar sesión en los demás',
    );
    if (!ok || !mounted) return;
    final closed = await runBusy(
      () => ref.read(devicesRepositoryProvider).closeOthers(),
      failed: 'No pudimos cerrarlas. Los demás siguen con tu sesión abierta.',
    );
    if (!closed || !mounted) return;
    ref.invalidate(otherDevicesProvider);
    showToast(context, 'Cerramos la sesión en los demás');
  }

  Future<void> _changePassword() async {
    final email = ref.read(currentUserProvider).email;
    final sent = await runBusy(
      () => ref.read(authRepositoryProvider).sendPasswordReset(email),
      failed: 'No pudimos enviar el enlace. Tu contraseña sigue igual.',
    );
    if (sent && mounted) showToast(context, 'Te enviamos un enlace a $email');
  }

  @override
  Widget build(BuildContext context) {
    final others = ref.watch(otherDevicesProvider);
    final list = others.value ?? const <SignedDevice>[];
    final onlyHere = others.hasValue && list.isEmpty;
    return AppPage(
      title: 'Dispositivos',
      subtitle: 'Dónde está abierta tu cuenta de Inti.',
      grouped: true,
      children: [
        SettingsBlock(
          note: onlyHere ? 'Tu sesión no está abierta en ningún otro.' : null,
          children: [
            const RowTile(
              leading: LeadingIcon(AppIcons.phone),
              title: 'Este teléfono',
              subtitle: 'Lo estás usando ahora',
            ),
            for (final d in list)
              RowTile(
                leading: LeadingIcon(
                  d.isTablet ? AppIcons.tablet : AppIcons.phone,
                ),
                title: d.name,
                subtitle: d.lastSeen,
              ),
          ],
        ),
        if (!others.hasValue)
          AsyncView(
            value: others,
            what: 'los demás dispositivos',
            onRetry: () => ref.invalidate(otherDevicesProvider),
            loading: const SkeletonRows(count: 1),
            builder: (_) => const SizedBox.shrink(),
          ),
        SettingsBlock(
          // Sin otros dispositivos no hay nada que reconocer.
          title: onlyHere ? 'Tu contraseña' : '¿No reconoces alguno?',
          children: [
            if (list.isNotEmpty)
              RowTile(
                leading: const LeadingIcon(AppIcons.signOut),
                title: 'Cerrar sesión en los demás',
                subtitle: 'Este teléfono sigue abierto.',
                showChevron: false,
                onTap: busy ? null : () => unawaited(_closeOthers(list)),
              ),
            RowTile(
              leading: const LeadingIcon(AppIcons.mail),
              title: 'Cambiar contraseña',
              subtitle: 'Te enviamos un enlace a tu correo.',
              showChevron: false,
              onTap: busy ? null : () => unawaited(_changePassword()),
            ),
          ],
        ),
      ],
    );
  }
}
