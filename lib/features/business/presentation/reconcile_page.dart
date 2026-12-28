import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// De donde salen las propuestas.
final List<ProviderBase<Object?>> _sources = [
  invoicesProvider,
  transactionsProvider,
];

/// Pagos por confirmar: de a uno, si este depósito es el pago de esa factura.
/// Así no se cobra dos veces ni quedan "sin pagar" facturas que ya llegaron.
class ReconcilePage extends ConsumerStatefulWidget {
  const ReconcilePage({super.key});

  @override
  ConsumerState<ReconcilePage> createState() => _ReconcilePageState();
}

class _ReconcilePageState extends ConsumerState<ReconcilePage> with BusyAction {
  /// Lo que se respondió en esta visita: cuánto pagó cada depósito confirmado
  /// y 0 para los que no eran.
  final Map<String, int> _answers = {};

  /// La que se está guardando y con qué respuesta. La lista cambia por debajo
  /// antes de terminar; la pantalla espera para pasar a la siguiente.
  ({ReconcileSuggestion match, bool yes})? _saving;

  /// Recién llegó la siguiente: un segundo toque en el mismo sitio era para la
  /// anterior.
  Timer? _settling;

  @override
  void dispose() {
    _settling?.cancel();
    super.dispose();
  }

  bool get _settled => !(_settling?.isActive ?? false);

  Future<void> _answer(ReconcileSuggestion s, {required bool yes}) async {
    if (busy || !_settled) return;
    final ledger = ref.read(businessLedgerProvider);
    final dismissed = ref.read(dismissedReconcileProvider.notifier);
    final lasting = lastingContext(context);
    final number = s.invoice.number;
    _saving = (match: s, yes: yes);
    final ok = await runBusy(
      () => yes ? ledger.confirm(s) : dismissed.add(s.id),
      failed: yes
          ? 'No pudimos confirmarlo. La factura sigue sin pagar.'
          : 'No pudimos guardar tu respuesta. Intenta de nuevo.',
    );
    if (mounted) {
      setState(() {
        _saving = null;
        if (ok) _answers[s.id] = yes ? s.deposit.amount : 0;
        _settling = Timer(AppMotion.reveal, () {});
      });
      final scroll = PrimaryScrollController.maybeOf(context);
      if (ok && scroll != null && scroll.hasClients) scroll.jumpTo(0);
    }
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      yes ? 'La factura $number quedó pagada' : 'Listo, no es el de $number',
      undo: () async {
        await (yes ? ledger.undoConfirm(s) : dismissed.remove(s.id));
        if (mounted) setState(() => _answers.remove(s.id));
      },
      undone: 'Te lo preguntamos otra vez',
    );
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = ref.watch(reconcileSuggestionsProvider);
    final pending = suggestions.value ?? const <ReconcileSuggestion>[];
    final saving = _saving;
    final current = saving?.match ?? pending.firstOrNull;
    final left = {for (final s in pending) s.id, ?saving?.match.id}.length;

    if (current == null) {
      void retry() => retryAll(ref, _sources);
      return AppPage.sky(
        title: 'Pagos por confirmar',
        header: suggestions.hasValue || suggestions.hasError
            ? const SizedBox.shrink()
            : const SkySkeleton(),
        children: [
          AsyncView(
            value: suggestions,
            what: 'tus pagos por confirmar',
            onRetry: retry,
            loading: LoadingRows(count: 3, onRetry: retry),
            builder: (_) => _Done(paid: _answers.values.toList()),
          ),
          FreshnessNotice(_sources),
        ],
      );
    }

    return AppPage.sky(
      title: 'Pagos por confirmar',
      // Cada propuesta lleva su clave: al pasar a la siguiente no hereda nada
      // de la anterior.
      header: _Turn(
        id: current.id,
        child: _Question(
          current,
          position: _answers.length + 1,
          total: _answers.length + left,
        ),
      ),
      footer: ActionBar(
        key: ValueKey(current.id),
        // Con texto grande va en el contenido: el pie no se come la pantalla.
        note: isLargeText(context) ? null : _Outcome(current),
        primary: AppButton(
          label: 'Sí, es este pago',
          loading: saving?.yes ?? false,
          loadingLabel: 'Confirmando…',
          onPressed: () => _answer(current, yes: true),
        ),
        secondary: AppButton.secondary(
          label: 'No es este pago',
          onPressed: busy ? null : () => _answer(current, yes: false),
        ),
      ),
      children: [
        FreshnessNotice(_sources),
        _Turn(id: current.id, child: _Evidence(current)),
      ],
    );
  }
}

/// La propuesta entra por la derecha y reemplaza a la anterior.
class _Turn extends StatelessWidget {
  const _Turn({required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: AppMotion.of(context, AppMotion.standard),
    switchInCurve: AppMotion.enter,
    // La anterior se va de una: dos preguntas encimadas no se leen.
    reverseDuration: Duration.zero,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: animation.drive(
          Tween(begin: const Offset(0.08, 0), end: Offset.zero),
        ),
        child: child,
      ),
    ),
    child: KeyedSubtree(key: ValueKey(id), child: child),
  );
}

class _Question extends StatelessWidget {
  const _Question(this.match, {required this.position, required this.total});

  final ReconcileSuggestion match;
  final int position;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final m = match;
    return Padding(
      padding: AppSpace.side.copyWith(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.xs,
        children: [
          if (total > 1)
            Text(
              '$position de $total',
              style: AppTypography.label.copyWith(color: c.onSkyMuted),
            ),
          Semantics(
            header: true,
            liveRegion: true,
            child: TitleText(
              '¿Este depósito de ${Cop.format(m.deposit.amount)} es el pago de '
              'la factura ${m.invoice.number} de ${m.invoice.client}?',
              style: AppTypography.title.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lo que coincide y lo que no, para decidir sin ir a buscar el depósito.
class _Evidence extends ConsumerWidget {
  const _Evidence(this.match);

  final ReconcileSuggestion match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final m = match;
    final account = (ref.watch(accountsProvider).value ?? const [])
        .where((a) => a.id == m.deposit.accountId)
        .firstOrNull;
    final now = ref.watch(nowProvider);
    final gap = Cop.format(m.difference.abs());
    final late = daysBetween(m.invoice.due, m.deposit.date) > 0;

    Widget row(String title, String subtitle, {required bool matches}) =>
        RowTile(
          leading: LeadingIcon(
            matches ? AppIcons.check : AppIcons.warning,
            // Lo que coincide va en tinta: el verde es de la plata que entra.
            tint: matches ? null : Tint(c.warning, c.warningSoft),
          ),
          title: title,
          subtitle: subtitle,
        );

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: RowGroup(
        children: [
          if (m.difference == 0)
            row('Es el mismo valor', 'Justo lo que te debe', matches: true)
          else
            row(
              'Entraron $gap ${m.difference < 0 ? 'menos' : 'más'}',
              'La factura es por ${Cop.format(m.invoice.total)}',
              matches: false,
            ),
          row(
            m.namesClient ? 'Nombra a tu cliente' : 'No nombra a tu cliente',
            'En el banco dice «${m.deposit.title}»',
            matches: m.namesClient,
          ),
          RowTile(
            leading: const LeadingIcon(AppIcons.calendar),
            title:
                'Entró el ${Dates.day(m.deposit.date, now)}'
                '${account == null ? '' : ' a ${account.shortName}'}',
            subtitle:
                'La factura ${late ? 'venció' : 'vence'} el '
                '${Dates.day(m.invoice.due, now)}',
          ),
          if (isLargeText(context))
            Padding(
              padding: AppSpace.side.copyWith(top: AppSpace.sm),
              child: _Outcome(m),
            ),
        ],
      ),
    );
  }
}

/// Qué pasa si dice que sí.
class _Outcome extends StatelessWidget {
  const _Outcome(this.match);

  final ReconcileSuggestion match;

  @override
  Widget build(BuildContext context) => Text(
    match.difference < 0
        ? 'Si es, la factura queda pagada aunque falten '
              '${Cop.format(-match.difference)}.'
        : 'Si es, la factura queda pagada. No sumamos otro ingreso.',
    style: AppTypography.small.copyWith(color: context.colors.inkMuted),
  );
}

/// Cierre: cuánto quedó en orden, o que no había nada.
class _Done extends StatelessWidget {
  const _Done({required this.paid});

  /// Cuánto entró por cada respuesta; 0 si no era el pago.
  final List<int> paid;

  @override
  Widget build(BuildContext context) {
    final confirmed = paid.where((v) => v > 0).toList();
    final total = confirmed.fold<int>(0, (s, v) => s + v);
    final (title, message) = paid.isEmpty
        ? (
            'No hay pagos por confirmar',
            'Cuando entre un depósito que parezca el pago de una factura, te '
                'preguntamos aquí.',
          )
        : confirmed.isEmpty
        ? (
            'Listo, ninguno era',
            'Esas facturas siguen sin pagar. Si entra otro depósito que '
                'parezca, te preguntamos.',
          )
        : (
            confirmed.length == 1
                ? 'Una factura menos por cobrar'
                : '${confirmed.length} facturas menos por cobrar',
            confirmed.length == 1
                ? 'Quedó pagada con el depósito de ${Cop.format(total)}.'
                : 'Quedaron pagadas con depósitos por ${Cop.format(total)}.',
          );
    return StateView(
      mood: paid.isEmpty ? StateMood.nothing : StateMood.success,
      title: title,
      message: message,
      actionLabel: 'Ver facturas',
      onAction: () => context.pushReplacement(Routes.invoices),
    );
  }
}
