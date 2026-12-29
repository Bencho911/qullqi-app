import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/phone/phone_settings.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/profile/presentation/widgets/settings_block.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/reminders/domain/reminders.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';

/// "9 a. m.", "10 p. m.". Con espacios duros: la hora no se parte.
String _hour(int h) =>
    '${h % 12 == 0 ? 12 : h % 12}\u00A0${h < 12 ? 'a' : 'p'}.\u00A0m.';

/// Qué avisos llegan, a dónde y a qué hora. Separa los que salen en el teléfono
/// de los que solo están en la campana: nadie debe esperar uno que no llega.
///
/// Para que lleguen hacen falta dos cosas: que la persona los encienda aquí y
/// que el teléfono los deje. Lo segundo se cambia afuera, así que se mira al
/// abrir la pantalla y cada vez que se vuelve a Inti.
class NotificationSettingsPage extends ConsumerStatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  ConsumerState<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState
    extends ConsumerState<NotificationSettingsPage> {
  /// Qué pasó al ir a los ajustes del teléfono; `null` si no ha ido.
  _Trip? _trip;

  PushPrefsNotifier get _push => ref.read(pushPrefsProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Lo que se sabía puede ser viejo: se pregunta otra vez al abrir.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(phoneAllowsNoticesProvider);
    });
  }

  /// Le pide el permiso al teléfono, que solo pregunta la primera vez, y vuelve
  /// a mirar si los deja. `false` si el teléfono no contestó.
  Future<bool> _askPhone() => runOrExplain(context, () async {
    await ref.read(localNotifierProvider).requestPermission();
    if (!mounted) return;
    ref.invalidate(phoneAllowsNoticesProvider);
    await ref.read(phoneAllowsNoticesProvider.future);
  }, failed: 'Tu teléfono no respondió. Intenta de nuevo.');

  Future<void> _toggle(bool on) async {
    if (!on) {
      setState(() => _trip = null);
      await _push.setEnabled(enabled: false);
      return;
    }
    // Ya los quiere y es el teléfono el que no deja: se arregla allá.
    if (ref.read(noticesBlockedProvider)) {
      await _openSettings();
      return;
    }
    // Primero para qué sirve; después, la pregunta del teléfono.
    final wants = await showAppSheet<bool>(
      context,
      title: '¿Te avisamos en el teléfono?',
      builder: (_) => const _WhyAllow(),
    );
    if (!(wants ?? false) || !mounted) return;
    if (!await _askPhone() || !mounted) return;
    // Aunque el teléfono haya dicho que no: los quiere. Si después los permite
    // en los ajustes, al volver ya están encendidos.
    await _push.setEnabled(enabled: true);
  }

  Future<void> _openSettings() async {
    final opened = await ref
        .read(phoneSettingsProvider)
        .open(notifications: true);
    if (mounted) setState(() => _trip = opened ? _Trip.gone : _Trip.closed);
  }

  /// Al volver de los ajustes: si ya los deja, lo celebra; si no, lo dice.
  void _checked(AsyncValue<bool>? before, AsyncValue<bool> now) {
    if (_trip == null || now.isLoading || !(before?.isLoading ?? false)) return;
    if (now.value ?? false) {
      setState(() => _trip = null);
      showToast(context, 'Avisos encendidos en este teléfono');
    } else if (_trip == _Trip.gone) {
      setState(() => _trip = _Trip.back);
    }
  }

  Future<void> _test() async {
    if (!await _askPhone() || !mounted) return;
    // Los quitaron en los ajustes del teléfono: ya lo dice la franja.
    if (ref.read(noticesBlockedProvider)) return;
    final sent = await runOrExplain(
      context,
      () => ref
          .read(localNotifierProvider)
          .showNow(
            Reminder(
              id: 1,
              when: ref.read(nowProvider),
              title: 'Aviso de prueba',
              subtitle: 'Prueba',
              body: 'Así te van a llegar los avisos de Inti.',
              route: Routes.notifications,
              kind: NoticeKind.payments,
            ),
          ),
      failed: 'No pudimos enviarlo. Intenta de nuevo.',
    );
    if (sent && mounted) showToast(context, 'Te enviamos un aviso de prueba');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(phoneAllowsNoticesProvider, _checked);
    final quiet = ref.watch(pushPrefsProvider.select((p) => p.quiet));
    final arrive = ref.watch(noticesReachPhoneProvider);
    final blocked = ref.watch(noticesBlockedProvider);
    final state = arrive
        ? 'Llegan a las ${_hour(reminderHour)}; si algo vence ese mismo día, a '
              'las ${_hour(dueDayHour)}'
        // Con letra grande, la franja que lo explica queda más abajo.
        : blocked
        ? 'Apagados en los ajustes del teléfono. Por ahora solo los ves en la '
              'campana.'
        : 'Apagados. Por ahora solo los ves en la campana.';
    final kinds = noticeKindsFor(
      hasBusiness: ref.watch(currentUserProvider).hasBusiness,
    );
    return AppPage(
      title: 'Ajustes de avisos',
      grouped: true,
      children: [
        SettingsBlock(
          withLeading: false,
          children: [
            SwitchTile(
              title: 'Avisos en este teléfono',
              subtitle: state,
              value: arrive,
              onChanged: (on) => unawaited(_toggle(on)),
            ),
            if (arrive) ...[
              _Quiet(value: quiet, onChanged: _push.setQuiet),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AppButton.text(
                    label: 'Enviar un aviso de prueba',
                    icon: AppIcons.bell,
                    onPressed: () => unawaited(_test()),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (blocked) _Blocked(trip: _trip, onOpen: _openSettings),
        _Kinds(
          title: 'En el teléfono y en la campana',
          kinds: kinds.where((k) => k.reachesPhone).toList(),
          note: arrive
              ? null
              : 'Mientras los avisos del teléfono estén apagados, estos solo '
                    'salen en la campana.',
        ),
        _Kinds(
          title: 'Solo en la campana',
          kinds: kinds.where((k) => !k.reachesPhone).toList(),
          note:
              'Cuando vence el permiso de un banco te lo decimos siempre en la '
              'campana.',
        ),
      ],
    );
  }
}

/// Cómo va el viaje a los ajustes del teléfono.
enum _Trip {
  /// Se abrieron: la persona está allá.
  gone,

  /// Volvió y el teléfono sigue sin dejar los avisos.
  back,

  /// No se pudieron abrir: hay que decir por dónde se llega.
  closed,
}

/// Los quiere, pero el teléfono no los deja. Se dice sola: aparece sin que
/// nadie la toque, al volver a la app o al negar el permiso.
class _Blocked extends StatelessWidget {
  const _Blocked({required this.trip, required this.onOpen});

  final _Trip? trip;
  final Future<void> Function() onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.md),
    child: InlineNotice(
      live: true,
      tone: MessageTone.warning,
      title: trip == _Trip.back
          ? 'Tu teléfono sigue sin dejar que Inti te avise'
          : 'Tu teléfono no deja que Inti te avise',
      message: trip == _Trip.closed
          ? 'No pudimos abrir los ajustes desde aquí. Ábrelos tú, entra a '
                'Notificaciones, elige Inti y permítelas. Al volver, aquí '
                'quedan encendidos.'
          : 'Permite las notificaciones de Inti en los ajustes del '
                'teléfono. Al volver, aquí quedan encendidos.',
      actionLabel: 'Abrir ajustes',
      onAction: () => unawaited(onOpen()),
    ),
  );
}

class _Kinds extends ConsumerWidget {
  const _Kinds({required this.title, required this.kinds, this.note});

  final String title;
  final List<NoticeKind> kinds;
  final String? note;

  /// El plazo real, separando lo que suena en el teléfono de lo que solo queda
  /// en la campana (ver `buildReminders`).
  String _detail(WidgetRef ref, NoticeKind kind) => switch (kind) {
    NoticeKind.invoices =>
      'El día antes de que venza una factura. Si se vence sin pagar, te lo '
          'decimos en la campana.',
    NoticeKind.recurring =>
      'El día antes de que se cobre. Si sube de precio, te lo decimos en la '
          'campana.',
    // Dependen de un dato que quizá falta.
    NoticeKind.obligations when ref.watch(taxDocumentProvider) == null =>
      '${kind.description} Primero escribe tu documento en Impuestos.',
    _ => kind.description,
  };

  Future<void> _set(
    BuildContext context,
    WidgetRef ref,
    NoticeKind kind, {
    required bool on,
  }) async {
    final app = lastingContext(context);
    try {
      await ref.read(noticePrefsProvider.notifier).toggle(kind, on: on);
    } on Object {
      if (!app.mounted) return;
      showToast(
        app,
        'No pudimos cambiar ese aviso. Sigue como estaba.',
        kind: ToastKind.failed,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(noticePrefsProvider);
    return SettingsBlock(
      title: title,
      note: note,
      withLeading: false,
      children: [
        for (final k in kinds)
          SwitchTile(
            title: k.title,
            subtitle: _detail(ref, k),
            value: on.contains(k),
            onChanged: (v) => unawaited(_set(context, ref, k, on: v)),
          ),
      ],
    );
  }
}

/// Horas en que el teléfono no suena.
class _Quiet extends StatelessWidget {
  const _Quiet({required this.value, required this.onChanged});

  final QuietHours value;
  final Future<void> Function(QuietHours) onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final to = value.toHour;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // El grupo de abajo ya se llama así: el lector lo oye una sola vez.
          ExcludeSemantics(
            child: Padding(
              padding: AppSpace.side,
              child: Text(
                'Horas de silencio',
                style: AppTypography.strong.copyWith(color: c.ink),
              ),
            ),
          ),
          ChoiceChips(
            label: 'Horas de silencio',
            options: [for (final q in QuietHours.values) Choice(q, q.label)],
            selected: value,
            onSelected: (q) => unawaited(onChanged(q)),
          ),
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xxs),
            child: Text(
              to == null
                  ? 'El teléfono suena a la hora del aviso.'
                  : 'En ese horario no te llega ninguno. Los que caigan ahí '
                        'esperan hasta las ${_hour(to)}',
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Para qué sirve el permiso, antes de que el teléfono lo pregunte.
class _WhyAllow extends StatelessWidget {
  const _WhyAllow();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Te recordamos lo que viene aunque Inti esté cerrada: pagos y '
            'tarjetas, facturas, CDT, cobros que se repiten e impuestos. Tú '
            'eliges cuáles y puedes apagarlos cuando quieras.',
            style: AppTypography.body.copyWith(color: context.colors.inkMuted),
          ),
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: 'Permitir avisos',
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton.secondary(
            label: 'Ahora no',
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}
