import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/transactions/domain/foreign_money.dart';

/// La cuenta elegida, con lo que hay en ella. Va en su propia moneda: es en la
/// que se escribe el monto y en la que viene su extracto.
class AccountChoice extends StatelessWidget {
  const AccountChoice({
    required this.label,
    required this.account,
    required this.onTap,
    super.key,
    this.error,
    this.warning,
  });

  /// "Pagaste con", "¿De qué cuenta es?".
  final String label;
  final Account? account;
  final VoidCallback onTap;
  final String? error;

  /// Aviso que no impide seguir.
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final verb = a?.isCard ?? false ? 'Debes' : 'Tienes';
    final holds = a == null ? null : '$verb ${holdsText(a)}';
    // Con letra grande, al lado del ícono "−$350.000" se partía en dos: va
    // debajo, con todo el ancho. Y si aun así no cabe, se ajusta entero.
    final below = holds != null && isLargeText(context);
    final field = PickField(
      label: label,
      value: a?.shortName ?? 'Elige una cuenta',
      placeholder: a == null,
      detail: below ? null : holds,
      semanticValue: a == null
          ? 'Sin elegir'
          : '${a.spokenName}. $verb ${holdsSpoken(a)}',
      leading: a == null ? const LeadingIcon(AppIcons.wallet) : AccountBadge(a),
      error: below ? null : error,
      warning: below ? null : warning,
      onTap: onTap,
    );
    if (!below) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        Padding(
          padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // El lector ya lo dijo con la cuenta.
              ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    holds,
                    style: AppTypography.amount.copyWith(
                      color: context.colors.inkMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              FieldMessage(error: error, warning: warning),
            ],
          ),
        ),
      ],
    );
  }
}
