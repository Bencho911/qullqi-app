import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/networth/data/net_worth_provider.dart';
import 'package:inti/features/networth/domain/net_worth.dart';

/// El patrimonio sobre el cielo, con lo que tienes y lo que debes. Tocarlo
/// lleva a su historia.
class AccountsHeader extends ConsumerWidget {
  const AccountsHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(scopeProvider);
    final accounts = ref.watch(accountsProvider);
    // Sin cuentas en esta vista, el estado vacío ocupa la pantalla.
    final none =
        accounts.hasValue &&
        !accounts.requireValue.any((a) => a.ownership.visibleIn(scope));
    return switch (ref.watch(netWorthProvider)) {
      AsyncData(:final value) when none && value.have == 0 =>
        const SizedBox.shrink(),
      AsyncData(:final value) => _Worth(
        // Al cambiar de vista es otra cifra: aparece, no cuenta desde la
        // anterior.
        key: ValueKey(scope),
        worth: value,
      ),
      AsyncError() => const SizedBox.shrink(),
      _ => const SkySkeleton(parts: true),
    };
  }
}

class _Worth extends StatefulWidget {
  const _Worth({required this.worth, super.key});

  final NetWorth worth;

  @override
  State<_Worth> createState() => _WorthState();
}

class _WorthState extends State<_Worth> {
  /// Cambió con la pantalla abierta (otra vista): el lector la dice sin que
  /// haya que ir a buscarla. No basta con la cifra, que lo hace en las demás
  /// pantallas: aquí es parte de un botón.
  bool _changed = false;

  String get _label =>
      widget.worth.incomplete ? 'Patrimonio incompleto' : 'Patrimonio';

  String get _spoken => '$_label: ${Cop.spoken(widget.worth.total)}';

  void _remember() {
    final store = context.getInheritedWidgetOfExactType<FigureMemory>()?.store;
    if (store?.changes(_spoken) ?? false) _changed = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _remember();
  }

  @override
  void didUpdateWidget(_Worth old) {
    super.didUpdateWidget(old);
    _remember();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget.worth;
    final caption = w.incomplete
        ? 'Falta sumar tus inversiones: no las pudimos cargar.'
        : 'Lo que tienes menos lo que debes.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            liveRegion: _changed ? true : null,
            child: Pressable(
              onTap: () => context.push(Routes.netWorth),
              shape: const RoundedRectangleBorder(),
              semanticLabel: '$_spoken. $caption Ver cómo ha cambiado',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Figure(label: _label, value: w.total, caption: caption),
                  Padding(
                    padding: AppSpace.side.copyWith(
                      top: AppSpace.xs,
                      bottom: AppSpace.sm,
                    ),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Ver cómo ha cambiado',
                            style: AppTypography.strong.copyWith(
                              color: c.action,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpace.xxs),
                        Icon(
                          AppIcons.next,
                          size: AppSize.iconSm,
                          color: c.action,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Padding(
          padding: AppSpace.side,
          child: PartsBar(
            parts: [
              Part('Tienes', w.have, c.ground),
              Part('Debes', w.debt, c.deficit),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.lg),
      ],
    );
  }
}
