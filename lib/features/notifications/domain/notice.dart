import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart' show IconData;

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Tipos de aviso que la persona puede encender o apagar.
enum NoticeKind {
  payments(
    'Pagos próximos',
    '3 días antes de que venza un pago o una tarjeta, y el mismo día.',
  ),
  budgets('Presupuestos', 'Cuando llegas al 80 % de un tope o te pasas.'),
  invoices(
    'Facturas de clientes',
    'Un día antes de que venza una factura, y cuando se vence sin pagar.',
  ),
  bigMovements(
    'Movimientos grandes',
    r'Cada vez que entra o sale más de $1.000.000.',
  ),
  transfers(
    'Traslados por revisar',
    'Cuando detectamos plata que pasa entre tus cuentas.',
  ),
  investments(
    'Vencimiento de inversiones',
    'Una semana antes de que venza un CDT.',
  ),
  recurring(
    'Cobros que se repiten',
    'Cuando una suscripción sube de precio o está por cobrarse.',
  ),
  anomalies(
    'Cobros para revisar',
    'Un cobro duplicado, más alto de lo normal o una comisión del banco.',
  ),
  obligations(
    'Fechas de impuestos',
    'Una semana antes de cada fecha de tu calendario.',
  ),
  reconcile(
    'Pagos por confirmar',
    'Cuando un depósito parece pagar una factura abierta.',
  );

  NoticeKind(this.title, this.description);

  final String title;
  final String description;

  /// Si también llega como notificación del teléfono. Los demás solo salen en
  /// la campana (ver `buildReminders`).
  bool get reachesPhone => switch (this) {
    payments || invoices || investments || recurring || obligations => true,
    budgets || bigMovements || transfers || anomalies || reconcile => false,
  };
}

/// Días antes del vencimiento en que avisamos un pago.
const int paymentNoticeDays = 3;

/// Desde este valor un movimiento es "grande".
const int bigMovementAmount = 1000000;

/// Cuántos días atrás miramos los movimientos grandes.
const int bigMovementDays = 7;

/// Días antes del vencimiento de una inversión en que avisamos.
const int maturityNoticeDays = 7;

/// Días antes de una fecha de impuestos en que avisamos.
const int obligationNoticeDays = 7;

/// Días antes de un cobro recurrente en que avisamos.
const int recurringNoticeDays = 3;

/// Cuánto tiempo después de una subida de precio se sigue avisando.
const int recurringRaiseNoticeDays = 30;

enum NoticeTone { info, warning, danger }

/// Cómo se cierra un aviso que no se va solo, porque nada cambia en los datos
/// cuando la persona ya lo atendió. Todos se pueden deshacer.
enum NoticeDismissal {
  twoPurchases(
    'Fueron dos compras',
    done: 'Listo, fueron dos compras',
    undone: 'Te lo preguntamos otra vez',
  ),
  known(
    'Ya lo sé',
    done: 'Listo, no te lo recordamos más',
    undone: 'Te lo volvemos a recordar',
  ),
  finished(
    'Ya lo hice',
    done: 'Listo, quedó como hecho',
    undone: 'Queda pendiente otra vez',
  );

  NoticeDismissal(this.label, {required this.done, required this.undone});

  /// El botón.
  final String label;

  /// Cómo quedó, y cómo queda si se deshace.
  final String done;
  final String undone;
}

/// Un aviso del centro de notificaciones. Se calcula a partir de los datos:
/// cuando la causa desaparece (pagaste, reconectaste), el aviso también.
@immutable
class Notice {
  const Notice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.icon,
    required this.tone,
    required this.route,
    this.ownership,
    this.actionLabel,
    this.dismissal,
  });

  /// Estable mientras la causa sea la misma, para recordar si ya se vio o si
  /// se cerró.
  final String id;

  /// `null`: sin resolverlo, las cuentas no dicen la verdad. No se puede
  /// apagar.
  final NoticeKind? kind;
  final String title;
  final String body;
  final IconData icon;
  final NoticeTone tone;

  /// A dónde lleva tocarlo.
  final String route;

  /// De qué parte de la plata habla; `null` si es de las dos.
  final Ownership? ownership;

  /// Qué hay que hacer ("Reconectar"). `null` si solo informa.
  ///
  /// Promete lo que se encuentra al llegar a [route], con ese nombre: el botón
  /// ("Pagar" lleva a "Pagar tarjeta") o, si no hay uno, lo que se ve ("Ver
  /// factura").
  final String? actionLabel;

  /// Cómo darlo por visto. `null` si se va solo al resolver su causa.
  final NoticeDismissal? dismissal;

  /// Pide resolver algo: cuenta en la campana y sale en el Inicio.
  bool get actionable => actionLabel != null;

  bool visibleIn(Scope scope) => ownership?.visibleIn(scope) ?? true;
}

/// "Tarjeta Visa" → "tarjeta Visa", para usarlo dentro de una frase.
String lowerFirst(String s) =>
    s.isEmpty ? s : '${s[0].toLowerCase()}${s.substring(1)}';

String _ymd(DateTime d) => '${d.year}-${d.month}-${d.day}';

/// Los ids de lo que se puede cerrar. Los miran también el movimiento y los
/// recordatorios del teléfono: lo que la persona ya respondió no se le vuelve a
/// preguntar en ninguna parte.
String anomalyNoticeId(Anomaly a) => 'anomaly:${a.id}';
String maturityNoticeId(Investment i) =>
    'maturity:${i.id}:${_ymd(i.maturity!)}';
String taxNoticeId(Obligation o) => 'tax:${o.id}';

/// El de una cuenta que se lleva a mano y quedó bajo cero. Vale por esa vez: si
/// se recupera y vuelve a caer es otro, aunque a este se le haya dicho "Ya lo
/// sé". Lo distingue el movimiento con que cayó.
String shortNoticeId(Account a, Iterable<Transaction> transactions) {
  final own = [
    for (final t in transactions)
      // Lo que se trajo de un extracto no movió el saldo.
      if (t.source != TransactionSource.imported && t.touches(a.id)) t,
  ]..sort((x, y) => y.date.compareTo(x.date));
  var balance = a.balance;
  for (final t in own) {
    balance -= t.effectOn(a.id);
    if (balance >= 0) return 'short:${a.id}:${t.id}';
  }
  return 'short:${a.id}';
}

/// Frases sueltas en una sola, con su punto final. Un nombre que termina en
/// punto ("Estudio Alameda S.A.S.") no agrega otro.
String fullSentences(List<String> parts) {
  final text = sentences(parts);
  return text.endsWith('.') ? text : '$text.';
}

/// Arma los avisos vigentes, del más urgente al menos urgente.
List<Notice> buildNotices({
  required DateTime now,
  required List<Account> accounts,
  required List<Commitment> commitments,
  required List<Transaction> transactions,
  required List<Budget> budgets,
  required List<Invoice> invoices,
  required bool hasBusiness,
  required Set<NoticeKind> enabled,
  List<Investment> investments = const [],
  List<RecurringCharge> recurring = const [],
  List<Anomaly> anomalies = const [],
  List<Obligation> obligations = const [],
  List<ReconcileSuggestion> reconcile = const [],
}) {
  bool visible(Ownership o) => hasBusiness || o == Ownership.personal;
  final notices = <Notice>[
    // Conexión: sin permiso no vemos movimientos nuevos. Siempre llega.
    for (final a in accounts)
      if (a.status == ConnectionStatus.needsReconnect && visible(a.ownership))
        Notice(
          id: 'reconnect:${a.id}',
          kind: null,
          title: 'Reconecta ${a.shortName}',
          body:
              'Venció el permiso: el saldo es del '
              '${Dates.day(a.lastSync, now)}.',
          icon: AppIcons.disconnect,
          tone: NoticeTone.danger,
          route: Routes.reconnect(a.id),
          ownership: a.ownership,
          actionLabel: 'Reconectar',
        ),
    for (final i in investments)
      if (i.needsReconnect && visible(i.ownership))
        Notice(
          id: 'reconnect-investment:${i.id}',
          kind: null,
          title: 'Reconecta ${i.place}',
          body: fullSentences([
            'Venció el permiso y no vemos el valor de hoy de ${i.name}',
          ]),
          icon: AppIcons.disconnect,
          tone: NoticeTone.danger,
          route: Routes.investment(i.id),
          ownership: i.ownership,
          actionLabel: 'Reconectar',
        ),
    // En una cuenta anotada a mano no puede haber menos de cero: falta anotar
    // plata que entró, y mientras tanto el disponible no dice la verdad.
    for (final a in accounts)
      if (a.isManual && !a.isCard && a.balance < 0 && visible(a.ownership))
        Notice(
          id: shortNoticeId(a, transactions),
          kind: null,
          title: '${a.shortName} está en rojo por ${Cop.format(-a.balance)}',
          body:
              'Anotaste más gastos que plata. Si te faltó un ingreso, '
              'regístralo.',
          icon: AppIcons.cash,
          tone: NoticeTone.warning,
          route: Routes.addIncomeTo(a.id),
          ownership: a.ownership,
          actionLabel: 'Registrar ingreso',
          dismissal: NoticeDismissal.known,
        ),
    if (enabled.contains(NoticeKind.investments))
      for (final i in investments)
        if (visible(i.ownership) &&
            i.maturity != null &&
            i.daysToMaturity(now)! >= 0 &&
            i.daysToMaturity(now)! <= maturityNoticeDays)
          Notice(
            id: maturityNoticeId(i),
            kind: NoticeKind.investments,
            title: 'Se acerca el vencimiento de ${i.name}',
            body: fullSentences([
              Dates.dueLabel(i.maturity!, now),
              'Decide si lo renuevas o lo retiras en ${i.place}',
            ]),
            icon: AppIcons.pending,
            tone: NoticeTone.warning,
            route: Routes.investment(i.id),
            ownership: i.ownership,
            actionLabel: 'Ver inversión',
            dismissal: NoticeDismissal.known,
          ),
    if (enabled.contains(NoticeKind.recurring))
      for (final r in recurring)
        if (visible(r.ownership)) ...[
          if (r.priceUp &&
              daysBetween(r.lastDate, now) <= recurringRaiseNoticeDays)
            Notice(
              id: 'recurring-up:${r.key}:${_ymd(r.lastDate)}',
              kind: NoticeKind.recurring,
              title: '${r.title} subió de precio',
              body:
                  'Pasó de ${Cop.format(r.previousAmount!)} a '
                  '${Cop.format(r.amount)} al mes.',
              icon: AppIcons.recurring,
              tone: NoticeTone.info,
              route: Routes.recurring,
              ownership: r.ownership,
            ),
          if (daysBetween(now, r.nextDate) >= 0 &&
              daysBetween(now, r.nextDate) <= recurringNoticeDays)
            Notice(
              id: 'recurring-next:${r.key}:${_ymd(r.nextDate)}',
              kind: NoticeKind.recurring,
              title:
                  '${r.title} se cobra '
                  '${switch (daysBetween(now, r.nextDate)) {
                    0 => 'hoy',
                    1 => 'mañana',
                    final n => 'en $n días',
                  }}',
              body: '${Cop.format(r.amount)}, como cada mes.',
              icon: AppIcons.recurring,
              tone: NoticeTone.info,
              route: Routes.recurring,
              ownership: r.ownership,
            ),
        ],
    if (enabled.contains(NoticeKind.anomalies))
      for (final a in anomalies)
        if (visible(a.transaction.ownership))
          Notice(
            id: anomalyNoticeId(a),
            kind: NoticeKind.anomalies,
            title: switch (a.kind) {
              AnomalyKind.duplicate =>
                'Posible cobro duplicado: ${a.transaction.title}',
              AnomalyKind.unusual =>
                'Cobro más alto de lo normal: ${a.transaction.title}',
              AnomalyKind.bankFee => 'Cobro del banco: ${a.transaction.title}',
            },
            body: switch (a.kind) {
              AnomalyKind.duplicate =>
                '${Cop.format(a.transaction.amount)} dos veces en menos de 2 '
                    'días. Si no lo reconoces, contacta a tu banco.',
              AnomalyKind.unusual =>
                'Pagaste ${Cop.format(a.transaction.amount)}; lo habitual es '
                    '${Cop.format(a.reference!)}.',
              AnomalyKind.bankFee =>
                '${Cop.format(a.transaction.amount)}. Es una comisión o '
                    'cuota de tu banco.',
            },
            icon: switch (a.kind) {
              AnomalyKind.duplicate => AppIcons.copy,
              AnomalyKind.unusual => AppIcons.warning,
              AnomalyKind.bankFee => AppIcons.bank,
            },
            tone: a.kind == AnomalyKind.bankFee
                ? NoticeTone.info
                : NoticeTone.warning,
            route: Routes.transaction(a.transaction.id),
            ownership: a.transaction.ownership,
            actionLabel: a.kind == AnomalyKind.duplicate ? 'Ver cobro' : null,
            dismissal: a.kind == AnomalyKind.duplicate
                ? NoticeDismissal.twoPurchases
                : null,
          ),
    if (enabled.contains(NoticeKind.obligations))
      for (final o in obligations)
        if (daysBetween(now, o.due) >= 0 &&
            daysBetween(now, o.due) <= obligationNoticeDays)
          Notice(
            id: taxNoticeId(o),
            kind: NoticeKind.obligations,
            title: '${o.title}: ${Dates.dueLabel(o.due, now).toLowerCase()}',
            body: fullSentences([
              o.detail,
              'Fecha de referencia: confírmala en la DIAN',
            ]),
            icon: AppIcons.taxes,
            tone: NoticeTone.warning,
            route: Routes.taxes,
            actionLabel: 'Ver fechas',
            dismissal: NoticeDismissal.finished,
          ),
    if (enabled.contains(NoticeKind.reconcile) && hasBusiness)
      for (final s in reconcile)
        Notice(
          id: 'reconcile:${s.id}',
          kind: NoticeKind.reconcile,
          title: 'Parece que ${s.invoice.client} ya pagó',
          body:
              '${s.deposit.title} por ${Cop.format(s.deposit.amount)} puede '
              'ser el pago de ${s.invoice.number}.',
          icon: AppIcons.reconcile,
          tone: NoticeTone.warning,
          route: Routes.reconcile,
          ownership: Ownership.business,
          actionLabel: 'Confirmar',
        ),
    if (enabled.contains(NoticeKind.invoices) && hasBusiness)
      for (final i in invoices)
        // Si ya hay un depósito que parece pagarla, basta con confirmarlo.
        if (i.statusAt(now) == InvoiceStatus.overdue &&
            !reconcile.any((s) => s.invoice.id == i.id))
          Notice(
            id: 'invoice:${i.id}',
            kind: NoticeKind.invoices,
            title: 'Factura vencida: ${i.client}',
            body:
                '${i.number} por ${Cop.format(i.total)}. '
                '${Dates.dueLabel(i.due, now)}.',
            icon: AppIcons.invoice,
            tone: NoticeTone.danger,
            route: Routes.invoice(i.id),
            ownership: Ownership.business,
            actionLabel: 'Ver factura',
          ),
    if (enabled.contains(NoticeKind.payments))
      for (final p in upcomingPayments(
        accounts: accounts,
        commitments: commitments,
        scope: Scope.all,
        now: now,
      ))
        if (visible(p.ownership) &&
            daysBetween(now, p.due) <= paymentNoticeDays)
          if (!p.minimumCovered)
            Notice(
              id: 'payment:${p.id}:${_ymd(p.due)}',
              kind: NoticeKind.payments,
              title: switch (p.kind) {
                PaymentKind.card => 'Paga tu ${lowerFirst(p.title)}',
                PaymentKind.bill || PaymentKind.tax => p.title,
              },
              body: '${p.dueLabel(now)}: ${Cop.format(p.amount)}.',
              icon: AppIcons.calendar,
              tone: p.overdueOn(now) ? NoticeTone.danger : NoticeTone.warning,
              route: p.route ?? Routes.payments,
              ownership: p.ownership,
              actionLabel: p.kind == PaymentKind.card ? 'Pagar' : 'Ver pago',
            )
          // Con el mínimo cubierto ya no hay prisa: informa, no insiste. Y
          // pasada la fecha, pagar el resto ya no evita los intereses.
          else if (daysBetween(now, p.due) >= 0)
            Notice(
              id: 'minimum:${p.id}:${_ymd(p.due)}',
              kind: NoticeKind.payments,
              title: 'Ya cubriste el mínimo de tu ${lowerFirst(p.title)}',
              body:
                  'Si pagas ${Cop.format(p.amount)} hasta el '
                  '${Dates.dayMonth(p.due)}, no te cobran intereses.',
              icon: AppIcons.card,
              tone: NoticeTone.info,
              route: p.route ?? Routes.payments,
              ownership: p.ownership,
            ),
    if (enabled.contains(NoticeKind.budgets))
      for (final b in budgets)
        if (visible(b.ownership))
          if (progressOf(b, transactions, now) case final p
              when p.status != BudgetStatus.ok)
            Notice(
              id: 'budget:${b.id}:${p.status.name}:${now.year}-${now.month}',
              kind: NoticeKind.budgets,
              title: p.status == BudgetStatus.over
                  ? 'Te pasaste en ${b.category.name}'
                  : 'Vas en el ${Cop.percent(p.ratio * 100)} de '
                        '${b.category.name}',
              body: p.status == BudgetStatus.over
                  ? 'Vas ${Cop.format(-p.left)} por encima del tope del mes.'
                  : 'Te quedan ${Cop.format(p.left)} para el resto del mes.',
              icon: b.category.icon,
              // Informa: ya pasó y no hay nada que "resolver".
              tone: p.status == BudgetStatus.over
                  ? NoticeTone.warning
                  : NoticeTone.info,
              route: Routes.budget(b.id),
              ownership: b.ownership,
            ),
    if (enabled.contains(NoticeKind.transfers))
      if (transactions
              .where((t) => t.needsReview && visible(t.ownership))
              .toList()
          case final review when review.isNotEmpty)
        Notice(
          id: 'transfers:${review.map((t) => t.id).join(',')}',
          kind: NoticeKind.transfers,
          title: review.length == 1
              ? 'Un movimiento parece un traslado'
              : '${review.length} movimientos parecen traslados',
          body: 'Revísalos para que no cuenten como gasto ni como ingreso.',
          icon: AppIcons.transfer,
          tone: NoticeTone.warning,
          route: Routes.reviewTransfers,
          ownership: switch (review.map((t) => t.ownership).toSet().toList()) {
            [final only] => only,
            _ => null,
          },
          actionLabel: 'Revisar',
        ),
    if (enabled.contains(NoticeKind.bigMovements))
      for (final t in transactions)
        if (visible(t.ownership) &&
            t.kind != TransactionKind.transfer &&
            t.amount >= bigMovementAmount &&
            daysBetween(t.date, now) <= bigMovementDays &&
            // Ya se pregunta por él en los pagos por confirmar.
            !reconcile.any((s) => s.deposit.id == t.id))
          Notice(
            id: 'big:${t.id}',
            kind: NoticeKind.bigMovements,
            title: t.kind == TransactionKind.income
                ? 'Entraron ${Cop.format(t.amount)}'
                : 'Salieron ${Cop.format(t.amount)}',
            body: fullSentences([t.title, Dates.relativeDay(t.date, now)]),
            icon: t.kind == TransactionKind.income
                ? AppIcons.income
                : AppIcons.expense,
            tone: NoticeTone.info,
            route: Routes.transaction(t.id),
            ownership: t.ownership,
          ),
  ];
  // Primero lo que hay que resolver; luego por urgencia y, dentro de cada
  // tono, el orden de arriba.
  final order = {for (final (i, n) in notices.indexed) n.id: i};
  return notices..sort((a, b) {
    if (a.actionable != b.actionable) return a.actionable ? -1 : 1;
    final byTone = b.tone.index.compareTo(a.tone.index);
    return byTone != 0 ? byTone : order[a.id]!.compareTo(order[b.id]!);
  });
}
