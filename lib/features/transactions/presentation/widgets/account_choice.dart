import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';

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
    return PickField(
      label: label,
      value: a?.shortName ?? 'Elige una cuenta',
      placeholder: a == null,
      detail: a == null ? null : accountHolds(a, ownMoney: true),
      semanticValue: a == null
          ? 'Sin elegir'
          : '${a.spokenName}. '
                '${accountHolds(a, ownMoney: true, spoken: true)}',
      leading: a == null ? const LeadingIcon(AppIcons.wallet) : AccountBadge(a),
      error: error,
      warning: warning,
      onTap: onTap,
    );
  }
}
