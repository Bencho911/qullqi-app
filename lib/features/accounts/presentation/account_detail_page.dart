import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/account_view.dart';
import 'package:inti/features/accounts/presentation/card_view.dart';

/// Detalle de una cuenta o de una tarjeta.
class AccountDetailPage extends ConsumerStatefulWidget {
  const AccountDetailPage({required this.id, super.key});

  final String id;

  @override
  ConsumerState<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends ConsumerState<AccountDetailPage> {
  /// La cuenta que se acaba de quitar: mientras la pantalla se cierra se sigue
  /// viendo, en vez de pasar por "ya no está".
  Account? _removed;

  void _leave(Account account) {
    if (context.leaveGone()) setState(() => _removed = account);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final account =
        _removed ?? accounts.value?.where((a) => a.id == widget.id).firstOrNull;
    if (account != null) {
      return account.isCard
          ? CardView(card: account, onRemoved: () => _leave(account))
          : AccountView(account: account, onRemoved: () => _leave(account));
    }
    return AppPage.sky(
      title: 'Cuenta',
      header: accounts.hasValue || accounts.failed
          ? const SizedBox.shrink()
          : const SkySkeleton(identity: true, caption: false),
      children: [
        AsyncView(
          value: accounts,
          what: 'esta cuenta',
          onRetry: () => ref.invalidate(accountsProvider),
          loading: LoadingRows(onRetry: () => ref.invalidate(accountsProvider)),
          builder: (_) => StateView(
            mood: StateMood.nothing,
            title: 'Esta cuenta ya no está en Inti',
            message: 'Puede que la hayas quitado.',
            actionLabel: 'Ver tus cuentas',
            onAction: () => context.go(Routes.accounts),
          ),
        ),
      ],
    );
  }
}
