import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

/// En iPhone, cubre la app mientras no está al frente: el selector de apps se
/// queda con una foto de la pantalla, y los saldos no son para quien mire.
///
/// En Android lo hace el sistema (ver `MainActivity`).
class PrivacyShade extends ConsumerStatefulWidget {
  const PrivacyShade({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<PrivacyShade> createState() => _PrivacyShadeState();
}

class _PrivacyShadeState extends ConsumerState<PrivacyShade> {
  late final AppLifecycleListener _lifecycle;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: () {
        if (!mounted || !context.isApple) return;
        // Sin sesión, o ya bloqueada, no hay nada que esconder.
        if (ref.read(sessionProvider).status != SessionStatus.unlocked) return;
        setState(() => _covered = true);
      },
      onResume: () {
        if (mounted && _covered) setState(() => _covered = false);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      IgnorePointer(
        ignoring: !_covered,
        child: AnimatedSwitcher(
          // Cubre al instante y se retira con un fundido, como el bloqueo.
          duration: Duration.zero,
          reverseDuration: AppMotion.of(context, AppMotion.fast),
          child: _covered
              ? ColoredBox(
                  color: context.colors.sky,
                  child: const Center(child: IntiMark(size: 96, onSky: true)),
                )
              : const SizedBox.shrink(),
        ),
      ),
    ],
  );
}
