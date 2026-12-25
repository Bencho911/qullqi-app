import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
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
class NotificationSettingsPage extends ConsumerStatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  ConsumerState<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState
    extends ConsumerState<NotificationSettingsPage> {
  /// El teléfono no dejó: se queda a la vista cómo activarlo.
  bool _denied = false;

  PushPrefsNotifier get _push => ref.read(pushPrefsProvider.notifier);

  Future<bool> _askPhone() async {
    final granted = await ref.read(localNotifierProvider).requestPermission();
    if (mounted) setState(() => _denied = !granted);
    return granted;
  }

  Future<void> _toggle(bool on) async {
    if (!on) {
      setState(() => _denied = false);
      await _push.setEnabled(enabled: false);
      return;
    }
    // Primero para qué sirve; después, la pregunta del teléfono.
    final wants = await showAppSheet<bool>(
      context,
      title: '¿Te avisamos en el teléfono?',
      builder: (_) => const _WhyAllow(),
    );
    if (!(wants ?? false) || !mounted) return;
    await _push.setEnabled(enabled: await _askPhone());
  }

  Future<void> _retry() async {
    if (await _askPhone()) await _push.setEnabled(enabled: true);
  }

  Future<void> _test() async {
    if (!await _askPhone()) {
      // Lo quitaron en los ajustes del teléfono: el interruptor no miente.
      await _push.setEnabled(enabled: false);
      return;
    }
    if (!mounted) return;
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
    final push = ref.watch(pushPrefsProvider);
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
              subtitle: push.enabled
                  ? 'Llegan a las ${_hour(reminderHour)}; si algo vence ese '
                        'mismo día, a las ${_hour(dueDayHour)}'
                  : 'Apagados. Por ahora solo los ves en la campana.',
              value: push.enabled,
              onChanged: (on) => unawaited(_toggle(on)),
            ),
            if (push.enabled) ...[
              _Quiet(value: push.quiet, onChanged: _push.setQuiet),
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
        if (_denied)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              tone: MessageTone.warning,
              title: 'Tu teléfono no deja que Inti te avise',
              message:
                  'Abre los ajustes del teléfono, entra a Notificaciones, '
                  'elige Inti y permítelas. Después vuelve aquí.',
              actionLabel: 'Ya las permití',
              onAction: () => unawaited(_retry()),
            ),
          ),
        _Kinds(
          title: 'En el teléfono y en la campana',
          kinds: kinds.where((k) => k.reachesPhone).toList(),
          note: push.enabled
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
            onChanged: (v) => unawaited(
              ref.read(noticePrefsProvider.notifier).toggle(k, on: v),
            ),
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
          Padding(
            padding: AppSpace.side,
            child: Text(
              'Horas de silencio',
              style: AppTypography.strong.copyWith(color: c.ink),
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
