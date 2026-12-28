import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inti/app/dev/gallery_page.dart';
import 'package:inti/app/not_found_page.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/app_shell.dart';
import 'package:inti/app/shortcuts.dart';
import 'package:inti/core/feel/motion_scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/features/accounts/presentation/account_detail_page.dart';
import 'package:inti/features/accounts/presentation/accounts_page.dart';
import 'package:inti/features/accounts/presentation/connect_account_page.dart';
import 'package:inti/features/accounts/presentation/manual_account_page.dart';
import 'package:inti/features/add/presentation/add_transaction_page.dart';
import 'package:inti/features/add/presentation/scan_receipt_page.dart';
import 'package:inti/features/auth/presentation/code_page.dart';
import 'package:inti/features/auth/presentation/create_pin_page.dart';
import 'package:inti/features/auth/presentation/phone_page.dart';
import 'package:inti/features/auth/presentation/reset_password_page.dart';
import 'package:inti/features/auth/presentation/sign_in_page.dart';
import 'package:inti/features/auth/presentation/sign_up_page.dart';
import 'package:inti/features/auth/presentation/welcome_page.dart';
import 'package:inti/features/business/presentation/accountant_page.dart';
import 'package:inti/features/business/presentation/bills_page.dart';
import 'package:inti/features/business/presentation/business_hub_page.dart';
import 'package:inti/features/business/presentation/invoice_detail_page.dart';
import 'package:inti/features/business/presentation/invoices_page.dart';
import 'package:inti/features/business/presentation/iva_page.dart';
import 'package:inti/features/business/presentation/new_bill_page.dart';
import 'package:inti/features/business/presentation/new_invoice_page.dart';
import 'package:inti/features/business/presentation/reconcile_page.dart';
import 'package:inti/features/debts/presentation/debt_plan_page.dart';
import 'package:inti/features/home/presentation/home_page.dart';
import 'package:inti/features/investments/presentation/add_investment_page.dart';
import 'package:inti/features/investments/presentation/connect_investment_page.dart';
import 'package:inti/features/investments/presentation/investment_detail_page.dart';
import 'package:inti/features/investments/presentation/investments_page.dart';
import 'package:inti/features/investments/presentation/simulator_page.dart';
import 'package:inti/features/investments/presentation/update_investment_value_page.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';
import 'package:inti/features/move_money/presentation/move_money_page.dart';
import 'package:inti/features/networth/presentation/net_worth_page.dart';
import 'package:inti/features/notifications/presentation/notifications_page.dart';
import 'package:inti/features/planning/presentation/budget_detail_page.dart';
import 'package:inti/features/planning/presentation/budget_editor_page.dart';
import 'package:inti/features/planning/presentation/contribute_page.dart';
import 'package:inti/features/planning/presentation/goal_detail_page.dart';
import 'package:inti/features/planning/presentation/new_goal_page.dart';
import 'package:inti/features/planning/presentation/planning_page.dart';
import 'package:inti/features/privacy/presentation/my_data_page.dart';
import 'package:inti/features/profile/presentation/change_pin_page.dart';
import 'package:inti/features/profile/presentation/devices_page.dart';
import 'package:inti/features/profile/presentation/edit_profile_page.dart';
import 'package:inti/features/profile/presentation/notification_settings_page.dart';
import 'package:inti/features/profile/presentation/profile_page.dart';
import 'package:inti/features/recurring/presentation/recurring_page.dart';
import 'package:inti/features/reports/presentation/category_expenses_page.dart';
import 'package:inti/features/reports/presentation/summaries_page.dart';
import 'package:inti/features/rules/presentation/rule_editor_page.dart';
import 'package:inti/features/rules/presentation/rules_page.dart';
import 'package:inti/features/sales/presentation/monthly_invoices_page.dart';
import 'package:inti/features/sales/presentation/new_monthly_invoice_page.dart';
import 'package:inti/features/sales/presentation/new_payment_link_page.dart';
import 'package:inti/features/sales/presentation/new_quote_page.dart';
import 'package:inti/features/sales/presentation/payment_links_page.dart';
import 'package:inti/features/sales/presentation/quote_detail_page.dart';
import 'package:inti/features/sales/presentation/quotes_page.dart';
import 'package:inti/features/sharing/presentation/group_detail_page.dart';
import 'package:inti/features/sharing/presentation/group_expense_page.dart';
import 'package:inti/features/sharing/presentation/groups_page.dart';
import 'package:inti/features/sharing/presentation/new_debt_page.dart';
import 'package:inti/features/sharing/presentation/new_group_page.dart';
import 'package:inti/features/sharing/presentation/new_shared_goal_page.dart';
import 'package:inti/features/sharing/presentation/person_debts_page.dart';
import 'package:inti/features/sharing/presentation/shared_goal_detail_page.dart';
import 'package:inti/features/sharing/presentation/shared_goals_page.dart';
import 'package:inti/features/sharing/presentation/sharing_hub_page.dart';
import 'package:inti/features/sharing/presentation/split_bill_page.dart';
import 'package:inti/features/statements/presentation/import_statement_page.dart';
import 'package:inti/features/taxes/presentation/taxes_page.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/account_transactions_page.dart';
import 'package:inti/features/transactions/presentation/review_transfers_page.dart';
import 'package:inti/features/transactions/presentation/transaction_detail_page.dart';
import 'package:inti/features/transactions/presentation/transactions_page.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Pantalla normal: se apila sobre la anterior con la transición y el gesto de
/// volver de cada sistema.
///
/// Cada ruta dice qué página usa. Con `builder:`, go_router no reconoce el
/// `MaterialApp` de Flutter y la abre sin transición ni gesto de volver.
GoRoute _stacked(String path, Widget Function(GoRouterState state) page) =>
    GoRoute(
      path: path,
      pageBuilder: (context, state) => stackedPage(state.pageKey, page(state)),
    );

/// Pantalla que se abre como tarea: se cierra con X.
GoRoute _task(String path, Widget Function(GoRouterState state) page) =>
    GoRoute(
      path: path,
      pageBuilder: (context, state) =>
          TaskPage(key: state.pageKey, child: page(state)),
    );

/// Pestaña: se ve al instante.
StatefulShellBranch _tab(
  String path,
  Widget Function(GoRouterState state) page,
) => StatefulShellBranch(
  routes: [
    GoRoute(
      path: path,
      pageBuilder: (context, state) =>
          NoTransitionPage<void>(key: state.pageKey, child: page(state)),
    ),
  ],
);

final routerProvider = Provider<GoRouter>((ref) {
  // Solo entrar o salir vuelve a evaluar a dónde puede ir la persona.
  // Refrescar rearma la pila que se reportó en el último cuadro: si también
  // contara bloquear (que tapa `LockGate`) o cambiar el nombre, la pantalla
  // que se acaba de cerrar volvería a abrirse, vacía, y quien esperaba el
  // resultado de otra se quedaría sin él.
  final sessionChanges = ValueNotifier<int>(0);
  ref
    ..listen(
      sessionProvider.select((s) => s.status == SessionStatus.signedOut),
      (_, _) => sessionChanges.value++,
    )
    ..onDispose(sessionChanges.dispose);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.home,
    refreshListenable: sessionChanges,
    errorPageBuilder: (context, state) =>
        stackedPage(state.pageKey, const NotFoundPage()),
    redirect: (context, state) {
      final status = ref.read(sessionProvider).status;
      final loc = state.matchedLocation;
      final isPublic = Routes.public.contains(loc);
      return switch (status) {
        SessionStatus.signedOut => isPublic ? null : Routes.welcome,
        // Bloqueada no cambia de pantalla: la tapa `LockGate`.
        SessionStatus.locked ||
        SessionStatus.unlocked => isPublic ? Routes.home : null,
      };
    },
    routes: [
      StatefulShellRoute(
        builder: (context, state, shell) => shell,
        navigatorContainerBuilder: (context, shell, children) => FrontKeyboard(
          child: AppShell(navigationShell: shell, children: children),
        ),
        branches: [
          _tab(Routes.home, (_) => const HomePage()),
          _tab(Routes.transactions, (_) => const TransactionsPage()),
          _tab(
            Routes.planning,
            (s) => PlanningPage(section: s.uri.queryParameters['seccion']),
          ),
          _tab(Routes.accounts, (_) => const AccountsPage()),
        ],
      ),
      _stacked(Routes.welcome, (state) => const WelcomePage()),
      _stacked(Routes.signUp, (state) => const SignUpPage()),
      _stacked(Routes.signUpPhone, (state) => const PhonePage()),
      _stacked(
        Routes.signUpCode,
        (state) => CodePage(
          phone: state.extra is String ? state.extra! as String : '',
        ),
      ),
      _stacked(Routes.createPin, (state) => const CreatePinPage()),
      _stacked(Routes.signIn, (state) => const SignInPage()),
      _stacked(Routes.resetPassword, (state) => const ResetPasswordPage()),
      _stacked(Routes.profile, (state) => const ProfilePage()),
      _stacked(
        Routes.transactionPattern,
        (state) => TransactionDetailPage(id: state.pathParameters['id']!),
      ),
      _stacked(
        Routes.accountTransactionsPattern,
        (state) => AccountTransactionsPage(id: state.pathParameters['id']!),
      ),
      _stacked(
        Routes.accountPattern,
        (state) => AccountDetailPage(id: state.pathParameters['id']!),
      ),
      _task(Routes.manualAccount, (state) => const ManualAccountPage()),
      _stacked(Routes.invoices, (state) => const InvoicesPage()),
      _task(Routes.newInvoice, (state) => const NewInvoicePage()),
      _stacked(
        Routes.invoicePattern,
        (state) => InvoiceDetailPage(id: state.pathParameters['id']!),
      ),
      _stacked(
        Routes.iva,
        (state) => IvaPage(period: state.uri.queryParameters['bimestre']),
      ),
      _stacked(
        Routes.budgetPattern,
        (state) => BudgetDetailPage(id: state.pathParameters['id']!),
      ),
      _task(
        Routes.budgetEditor,
        (state) => BudgetEditorPage(editId: state.uri.queryParameters['id']),
      ),
      _task(Routes.newGoal, (state) => const NewGoalPage()),
      _task(
        Routes.contributePattern,
        (state) => ContributePage(goalId: state.pathParameters['id']!),
      ),
      _stacked(
        Routes.goalPattern,
        (state) => GoalDetailPage(id: state.pathParameters['id']!),
      ),
      // Los atajos llegan como enlace: abren el Inicio y encima su pantalla.
      GoRoute(
        path: Routes.shortcutPattern,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: _ShortcutPage(state.pathParameters['id'] ?? ''),
        ),
      ),
      _stacked(
        Routes.summaries,
        (state) => SummariesPage(
          month: DateTime.tryParse('${state.uri.queryParameters['mes']}-01'),
        ),
      ),
      _stacked(
        Routes.categoryExpensesPattern,
        (state) => CategoryExpensesPage(
          categoryId: state.pathParameters['id']!,
          from: DateTime.tryParse(state.uri.queryParameters['desde'] ?? ''),
          to: DateTime.tryParse(state.uri.queryParameters['hasta'] ?? ''),
        ),
      ),
      _stacked(Routes.myData, (state) => const MyDataPage()),
      _stacked(Routes.sharingHub, (state) => const SharingHubPage()),
      _stacked(Routes.groups, (state) => const GroupsPage()),
      _task(Routes.newGroup, (state) => const NewGroupPage()),
      _task(
        Routes.addSharedExpensePattern,
        (state) => AddSharedExpensePage(groupId: state.pathParameters['id']!),
      ),
      _stacked(
        Routes.groupPattern,
        (state) => GroupDetailPage(id: state.pathParameters['id']!),
      ),
      _task(Routes.splitBill, (state) => const SplitBillPage()),
      _stacked(Routes.personDebts, (state) => const PersonDebtsPage()),
      _task(Routes.newDebt, (state) => const NewDebtPage()),
      _stacked(Routes.sharedGoals, (state) => const SharedGoalsPage()),
      _task(Routes.newSharedGoal, (state) => const NewSharedGoalPage()),
      _stacked(
        Routes.sharedGoalPattern,
        (state) => SharedGoalDetailPage(id: state.pathParameters['id']!),
      ),
      _stacked(Routes.businessHub, (state) => const BusinessHubPage()),
      _stacked(Routes.quotes, (state) => const QuotesPage()),
      _task(Routes.newQuote, (state) => const NewQuotePage()),
      _stacked(
        Routes.quotePattern,
        (state) => QuoteDetailPage(id: state.pathParameters['id']!),
      ),
      _stacked(
        Routes.invoiceTemplates,
        (state) => const RecurringInvoicesPage(),
      ),
      _task(
        Routes.newInvoiceTemplate,
        (state) => const NewInvoiceTemplatePage(),
      ),
      _stacked(Routes.reconcile, (state) => const ReconcilePage()),
      _stacked(Routes.bills, (state) => const BillsPage()),
      _task(Routes.newBill, (state) => const NewBillPage()),
      _stacked(Routes.accountant, (state) => const AccountantPage()),
      _stacked(Routes.paymentLinks, (state) => const PaymentLinksPage()),
      _task(
        Routes.newPaymentLink,
        (state) =>
            NewPaymentLinkPage(invoiceId: state.uri.queryParameters['factura']),
      ),
      _stacked(Routes.taxes, (state) => const TaxesPage()),
      _stacked(Routes.netWorth, (state) => const NetWorthPage()),
      _stacked(Routes.debtPlan, (state) => const DebtPlanPage()),
      _stacked(Routes.recurring, (state) => const RecurringPage()),
      _stacked(Routes.rules, (state) => const RulesPage()),
      _task(
        Routes.newRule,
        (state) => RuleEditorPage(
          keyword: state.uri.queryParameters['comercio'],
          categoryId: state.uri.queryParameters['categoria'],
        ),
      ),
      _stacked(Routes.investments, (state) => const InvestmentsPage()),
      _stacked(
        Routes.investmentPattern,
        (state) => InvestmentDetailPage(id: state.pathParameters['id']!),
      ),
      _task(
        Routes.updateInvestmentPattern,
        (state) => UpdateInvestmentValuePage(id: state.pathParameters['id']!),
      ),
      _task(Routes.addInvestment, (state) => const AddInvestmentPage()),
      _task(Routes.connectInvestment, (state) => const ConnectInvestmentPage()),
      _stacked(
        Routes.simulator,
        (state) => SimulatorPage(
          goalId: state.uri.queryParameters['meta'],
          initial: int.tryParse(state.uri.queryParameters['inicial'] ?? ''),
          rate: double.tryParse(state.uri.queryParameters['tasa'] ?? ''),
        ),
      ),
      _stacked(Routes.reviewTransfers, (state) => const ReviewTransfersPage()),
      _task(Routes.editProfile, (state) => const EditProfilePage()),
      _task(Routes.changePin, (state) => const ChangePinPage()),
      _stacked(Routes.devices, (state) => const DevicesPage()),
      _stacked(
        Routes.notificationSettings,
        (state) => const NotificationSettingsPage(),
      ),
      _stacked(Routes.notifications, (state) => const NotificationsPage()),
      _task(
        Routes.moveMoney,
        (state) => MoveMoneyPage(
          preset: state.extra is MovePreset ? state.extra! as MovePreset : null,
        ),
      ),
      _task(
        Routes.addExpense,
        (state) => AddTransactionPage(
          kind: TransactionKind.expense,
          prefill: state.extra is AddPrefill
              ? state.extra! as AddPrefill
              : null,
        ),
      ),
      _task(
        Routes.addIncome,
        (state) => AddTransactionPage(
          kind: TransactionKind.income,
          prefill: AddPrefill(accountId: state.uri.queryParameters['cuenta']),
        ),
      ),
      _task(
        Routes.importStatement,
        (state) =>
            ImportStatementPage(accountId: state.uri.queryParameters['cuenta']),
      ),
      _task(Routes.scanReceipt, (state) => const ScanReceiptPage()),
      _task(
        Routes.connectAccount,
        (state) => ConnectAccountPage(
          reconnectAccountId: state.uri.queryParameters['reconectar'],
        ),
      ),
      if (kDebugMode) _stacked(Routes.gallery, (state) => const GalleryPage()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Paso intermedio de un atajo (`inti:///atajo/registrar-gasto`): deja el
/// Inicio debajo para que cerrar la pantalla no saque de la app.
class _ShortcutPage extends StatefulWidget {
  const _ShortcutPage(this.id);

  final String id;

  @override
  State<_ShortcutPage> createState() => _ShortcutPageState();
}

class _ShortcutPageState extends State<_ShortcutPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final router = GoRouter.of(context);
      final route = AppShortcuts.routeFor(widget.id) ?? Routes.home;
      if (!Routes.isTab(route)) router.go(Routes.home);
      unawaited(openFromOutside(router, route));
    });
  }

  @override
  Widget build(BuildContext context) => ColoredBox(color: context.colors.sky);
}
