import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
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
    // Cómo salió se dice aunque ya no esté en esta pantalla, y al volver a ella
    // la lista es la de ahora.
    final app = lastingContext(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final closed = await runBusy(
      () => ref.read(devicesRepositoryProvider).closeOthers(),
      failed: 'No pudimos cerrarlas. Los demás siguen con tu sesión abierta.',
    );
    if (!closed) return;
    container.invalidate(otherDevicesProvider);
    if (app.mounted) showToast(app, 'Cerramos la sesión en los demás');
  }

  Future<void> _changePassword() async {
    final app = lastingContext(context);
    final email = ref.read(currentUserProvider).email;
    final sent = await runBusy(
      () => ref.read(authRepositoryProvider).sendPasswordReset(email),
      failed: 'No pudimos enviar el enlace. Tu contraseña sigue igual.',
    );
    if (sent && app.mounted) showToast(app, 'Te enviamos un enlace a $email');
  }

  void _retry() => ref.invalidate(otherDevicesProvider);

  @override
  Widget build(BuildContext context) {
    final others = ref.watch(otherDevicesProvider).settled;
    final list = others.value ?? const <SignedDevice>[];
    final onlyHere = others.hasValue && list.isEmpty;
    final loading = !others.hasValue && !others.hasError;
    const what = 'los demás dispositivos';
    return AppPage(
      title: 'Dispositivos',
      subtitle: 'Dónde está abierta tu cuenta de Inti.',
      grouped: true,
      children: [
        StaleNotice(sources: [others], what: what, onRetry: _retry),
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
            if (loading)
              Semantics(
                label: 'Cargando $what',
                liveRegion: true,
                child: _LoadingDevice(onRetry: _retry),
              ),
          ],
        ),
        if (others.failed)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: SectionError(
              what: what,
              retrying: others.isLoading,
              onRetry: _retry,
            ),
          ),
        SettingsBlock(
          // Sin otros dispositivos no hay nada que reconocer.
          title: onlyHere ? 'Tu contraseña' : '¿No reconoces alguno?',
          children: [
            // Mientras carga ya está en su sitio, apagada: así nada se corre
            // cuando la persona va a tocar.
            if (loading || list.isNotEmpty)
              RowTile(
                leading: const LeadingIcon(AppIcons.signOut),
                title: 'Cerrar sesión en los demás',
                subtitle: 'Este teléfono sigue abierto.',
                showChevron: false,
                enabled: !loading,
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

/// Un dispositivo que aún no llega, con la forma de su fila. Si tarda de más,
/// lo dice.
class _LoadingDevice extends StatelessWidget {
  const _LoadingDevice({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    // Crece con la letra, como la fila que viene: "iPad" y "Medellín, hace 3
    // días".
    final scaler = MediaQuery.textScalerOf(context);
    Widget line(TextStyle style, double width, double height) => SizedBox(
      height: scaler.scale(style.fontSize! * style.height!),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Skeleton(
          width: scaler.scale(width),
          height: scaler.scale(height),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSize.row),
          child: Padding(
            padding: AppSpace.side.copyWith(
              top: AppSpace.sm - 2,
              bottom: AppSpace.sm - 2,
            ),
            child: Row(
              crossAxisAlignment: isLargeText(context)
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                const Skeleton(height: AppSize.leading, circle: true),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      line(AppTypography.strong, 40, 14),
                      line(AppTypography.small, 132, 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SkeletonRows(count: 0, onRetry: onRetry),
      ],
    );
  }
}
