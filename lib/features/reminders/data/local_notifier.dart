import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/notifications/data/dismissed_notices.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/reminders/domain/reminders.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Notificaciones programadas en el teléfono (no necesitan servidor).
abstract interface class LocalNotifier {
  /// Prepara las notificaciones. [onOpen] recibe la ruta a la que lleva la
  /// que la persona tocó.
  Future<void> init({required void Function(String route) onOpen});

  /// Pide permiso para mostrar avisos. `true` si lo concedió.
  Future<bool> requestPermission();

  /// Si el teléfono los deja ahora mismo. No le pregunta nada a la persona.
  Future<bool> allowed();

  /// Deja programados exactamente [reminders] (con lista vacía, ninguno).
  Future<void> replaceAll(List<Reminder> reminders);

  /// Muestra una notificación ahora mismo (la de prueba).
  Future<void> showNow(Reminder reminder);
}

/// No hace nada: pruebas y plataformas sin notificaciones.
class NoopLocalNotifier implements LocalNotifier {
  const NoopLocalNotifier();

  @override
  Future<void> init({required void Function(String route) onOpen}) async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool> allowed() async => true;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {}

  @override
  Future<void> showNow(Reminder reminder) async {}
}

/// El notificador real se pone en `main`; por defecto no hace nada.
final localNotifierProvider = Provider<LocalNotifier>(
  (ref) => const NoopLocalNotifier(),
);

/// Si el teléfono deja que Inti avise. El permiso se da y se quita en los
/// ajustes del teléfono, afuera: se vuelve a mirar cada vez que se regresa.
final phoneAllowsNoticesProvider = FutureProvider<bool>((ref) {
  final life = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(life.dispose);
  return ref.watch(localNotifierProvider).allowed();
});

/// Si la persona los quiere en este teléfono pero el teléfono no los deja.
final noticesBlockedProvider = Provider<bool>(
  (ref) =>
      ref.watch(pushPrefsProvider.select((p) => p.enabled)) &&
      ref.watch(phoneAllowsNoticesProvider).value == false,
);

/// Si los avisos llegan de verdad a este teléfono: la persona los encendió y el
/// teléfono los deja. Es lo que se muestra; nunca solo lo que se eligió.
final noticesReachPhoneProvider = Provider<bool>(
  (ref) =>
      ref.watch(pushPrefsProvider.select((p) => p.enabled)) &&
      !ref.watch(noticesBlockedProvider),
);

/// Los recordatorios que deben estar programados; `null` mientras carga lo
/// necesario para calcularlos (así no se borra lo programado sin motivo).
final reminderPlanProvider = Provider<List<Reminder>?>((ref) {
  final prefs = ref.watch(pushPrefsProvider);
  if (!prefs.enabled) return const [];
  // Sin sesión no queda nada programado. Bloqueada, todo sigue como estaba:
  // justo cuando no se mira la app es cuando los avisos hacen falta.
  switch (ref.watch(sessionProvider.select((s) => s.status))) {
    case SessionStatus.signedOut:
      return const [];
    case SessionStatus.locked:
      return null;
    case SessionStatus.unlocked:
      break;
  }
  // Con el permiso negado, programar falla y no se repite. Sin nada programado,
  // al volver a darlo el plan cambia y se programa completo.
  final phone = ref.watch(phoneAllowsNoticesProvider);
  if (phone.value == false) return const [];
  if (!phone.hasValue && !phone.hasError) return null;
  final accounts = ref.watch(accountsProvider).value;
  final commitments = ref.watch(openCommitmentsProvider).value;
  final transactions = ref.watch(transactionsProvider).value;
  final invoices = ref.watch(invoicesProvider).value;
  if (accounts == null ||
      commitments == null ||
      transactions == null ||
      invoices == null) {
    return null;
  }
  final now = ref.watch(nowProvider);
  final hasBusiness = ref.watch(currentUserProvider).hasBusiness;
  final investments = ref.watch(investmentsProvider).value ?? const [];
  final document = ref.watch(taxDocumentProvider);
  final plan = buildReminders(
    now: now,
    payments: upcomingPayments(
      accounts: accounts,
      commitments: commitments,
      scope: Scope.all,
      now: now,
    ),
    invoices: invoices,
    investments: investments,
    recurring: ref.watch(recurringProvider).value ?? const [],
    obligations: document == null
        ? const []
        : buildTaxCalendar(
            document: document,
            now: now,
            hasBusiness: hasBusiness,
          ),
    enabled: ref.watch(noticePrefsProvider),
    hasBusiness: hasBusiness,
    // Lo que se cerró en los avisos tampoco suena en el teléfono.
    dismissed: ref.watch(dismissedNoticesProvider),
  );
  return applyQuietHours(plan, prefs.quiet);
});

/// Implementación con `flutter_local_notifications` (iOS y Android).
class FlutterLocalNotifier implements LocalNotifier {
  FlutterLocalNotifier({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  void Function(String route)? _onOpen;

  static const _category = 'inti.reminder';

  /// El canal de Android con todos los avisos: "Avisos de Inti".
  static const _channel = 'avisos';
  static const _openAction = 'open';
  static const _snoozeAction = 'snooze';

  @override
  Future<void> init({required void Function(String route) onOpen}) async {
    _onOpen = onOpen;
    tzdata.initializeTimeZones();
    // Colombia no cambia de hora: una sola zona para todo el país.
    tz.setLocalLocation(tz.getLocation('America/Bogota'));
    await _plugin.initialize(
      settings: InitializationSettings(
        // Silueta: Android pinta de blanco cualquier ícono a color.
        android: const AndroidInitializationSettings('ic_stat_inti'),
        iOS: DarwinInitializationSettings(
          // El permiso se pide cuando la persona activa los avisos.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            DarwinNotificationCategory(
              _category,
              actions: [
                DarwinNotificationAction.plain(
                  _openAction,
                  'Ver',
                  options: {DarwinNotificationActionOption.foreground},
                ),
                // Abre la app: en segundo plano no hay quien lo programe, y
                // el aviso se perdería.
                DarwinNotificationAction.plain(
                  _snoozeAction,
                  'Recordármelo mañana',
                  options: {DarwinNotificationActionOption.foreground},
                ),
              ],
            ),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: _onResponse,
    );
    // Si la app se abrió tocando una notificación, también lleva a su pantalla.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    if ((launch?.didNotificationLaunchApp ?? false) && response != null) {
      _onResponse(response);
    }
  }

  void _onResponse(NotificationResponse response) {
    final data = decodePayload(response.payload);
    if (data == null) return;
    if (response.actionId == _snoozeAction) {
      unawaited(_snooze(data));
      return;
    }
    final route = data['route'];
    if (route is String) _onOpen?.call(route);
  }

  /// Vuelve a mostrarla mañana a las 9.
  Future<void> _snooze(Map<String, Object?> data) async {
    final tomorrow = tz.TZDateTime.now(tz.local).add(const Duration(days: 1));
    final when = tz.TZDateTime(
      tz.local,
      tomorrow.year,
      tomorrow.month,
      tomorrow.day,
      reminderHour,
    );
    await _plugin.zonedSchedule(
      id: stableId('posponer:${data['route']}:${when.toIso8601String()}'),
      scheduledDate: when,
      notificationDetails: _details(
        subtitle: '${data['subtitle'] ?? ''}',
        body: '${data['body'] ?? ''}',
        thread: '${data['kind'] ?? 'avisos'}',
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: '${data['title'] ?? 'Inti'}',
      body: '${data['body'] ?? ''}',
      payload: jsonEncode({...data, _snoozedKey: true}),
    );
  }

  /// Marca lo que la persona pospuso: no sale del plan, así que rehacerlo no
  /// lo puede borrar.
  static const _snoozedKey = 'pospuesto';

  NotificationDetails _details({
    required String subtitle,
    required String body,
    required String thread,
  }) => NotificationDetails(
    iOS: DarwinNotificationDetails(
      subtitle: subtitle,
      threadIdentifier: thread,
      categoryIdentifier: _category,
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentSound: true,
    ),
    android: AndroidNotificationDetails(
      _channel,
      'Avisos de Inti',
      channelDescription: 'Pagos, cobros y cosas por revisar.',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      subText: subtitle,
      groupKey: thread,
      styleInformation: BigTextStyleInformation(body),
      actions: [
        const AndroidNotificationAction(
          _snoozeAction,
          'Mañana',
          showsUserInterface: true,
        ),
      ],
    ),
  );

  @override
  Future<bool> requestPermission() async {
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<bool> allowed() async {
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      final now = await ios.checkPermissions();
      return now != null && (now.isEnabled || now.isProvisionalEnabled);
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return false;
    return (await android.areNotificationsEnabled() ?? false) &&
        !await _muted(android);
  }

  /// Android también deja callar solo «Avisos de Inti» y no la app entera.
  Future<bool> _muted(AndroidFlutterLocalNotificationsPlugin android) async {
    try {
      final channels = await android.getNotificationChannels() ?? const [];
      return channels.any(
        (c) => c.id == _channel && c.importance == Importance.none,
      );
    } on Object {
      // Si no se puede saber, manda el permiso de la app.
      return false;
    }
  }

  @override
  Future<void> showNow(Reminder reminder) async {
    await _plugin.show(
      id: stableId('prueba:${reminder.id}'),
      title: reminder.title,
      body: reminder.body,
      notificationDetails: _details(
        subtitle: reminder.subtitle,
        body: reminder.body,
        thread: reminder.kind.name,
      ),
      payload: reminder.payload,
    );
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    // De a una, y nunca todas de un golpe: en iPhone la lectura de los avisos
    // del banco tiene programada la suya, con la que se prueba cada día
    // (ios/Runner/BankNotices/AlertHealth.swift).
    for (final p in await _plugin.pendingNotificationRequests()) {
      final snoozed = decodePayload(p.payload)?[_snoozedKey] == true;
      if (snoozed && reminders.isNotEmpty) continue;
      await _plugin.cancel(id: p.id);
    }
    for (final r in reminders) {
      await _plugin.zonedSchedule(
        id: r.id,
        scheduledDate: tz.TZDateTime.from(r.when, tz.local),
        notificationDetails: _details(
          subtitle: r.subtitle,
          body: r.body,
          thread: r.kind.name,
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: r.title,
        body: r.body,
        payload: r.payload,
      );
    }
  }
}

/// Lee lo que guarda una notificación; `null` si no es de Inti.
@visibleForTesting
Map<String, Object?>? decodePayload(String? payload) {
  if (payload == null) return null;
  try {
    final decoded = jsonDecode(payload);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}
