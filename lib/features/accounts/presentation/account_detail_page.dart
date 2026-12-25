import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_tokens.dart';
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
    setState(() => _removed = account);
    context.pop();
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
      header: accounts.isLoading && !accounts.hasValue
          ? const _HeaderSkeleton()
          : const SizedBox.shrink(),
      children: [
        AsyncView(
          value: accounts,
          what: 'esta cuenta',
          onRetry: () => ref.invalidate(accountsProvider),
          loading: const Padding(
            padding: EdgeInsets.only(top: AppSpace.xl),
            child: SkeletonRows(),
          ),
          builder: (_) => StateView(
            mood: StateMood.nothing,
            title: 'Esta cuenta ya no está en Inti',
            message: 'Puede que la hayas desconectado o eliminado.',
            actionLabel: 'Ver tus cuentas',
            onAction: () => context.go(Routes.accounts),
          ),
        ),
      ],
    );
  }
}

class _HeaderSkeleton extends StatelessWidget {
  const _HeaderSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: AppSpace.side,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: AppSpace.xxs),
        Row(
          children: [
            Skeleton(height: 48, circle: true, onSky: true),
            SizedBox(width: AppSpace.sm),
            Skeleton(width: 140, height: 20, onSky: true),
          ],
        ),
        SizedBox(height: AppSpace.lg),
        Skeleton(width: 168, height: 18, onSky: true),
        SizedBox(height: AppSpace.sm),
        Skeleton(width: 240, height: 44, onSky: true),
        SizedBox(height: AppSpace.xl),
      ],
    ),
  );
}
