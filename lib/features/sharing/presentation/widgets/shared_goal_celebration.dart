import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';

/// Completaron una meta. Se celebra igual que una propia; aquí cada escalón es
/// lo que puso una persona.
class SharedGoalCelebration extends ConsumerWidget {
  const SharedGoalCelebration({
    required this.before,
    required this.after,
    super.key,
  });

  /// La meta justo antes y justo después de lo último que se separó.
  final SharedGoal before;
  final SharedGoal after;

  /// "en 6 meses": cuánto tomó, como lo dirían ellos.
  static String? _took(SharedGoal g, DateTime now) {
    final first = g.contributions
        .map((c) => c.date)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final days = daysBetween(first, now);
    if (days < 1) return null;
    if (days < 30) return days == 1 ? 'en 1 día' : 'en $days días';
    return 'en ${Dates.span((days / 30.4).round())}';
  }

  Future<void> _tell(BuildContext context, WidgetRef ref) => shareText(
    context,
    ref,
    '¡Completamos ${after.name}! Entre todos separamos '
    '${Cop.format(after.saved)}.',
    copied: 'Copiamos la noticia',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = after;
    final others = [
      for (final m in g.members)
        if (!m.isMe) m,
    ];
    final took = _took(g, ref.watch(nowProvider));
    // Reemplaza a "Separar plata" sin cambiar de ruta: la pantalla dice cómo se
    // llama ahora.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      namesRoute: true,
      label: 'Meta completa',
      child: Celebration(
        from: before.ratio,
        scene: (frame) => _Steps(g, frame),
        title: 'Completaron ${g.name}',
        message:
            'Entre ${namesOf(g.members)} separaron '
            '${[Cop.format(g.saved), ?took].join(' ')}.',
        actions: ActionBar(
          primary: AppButton(
            label: 'Ver la meta',
            onPressed: () => context.finish(),
          ),
          // Nadie más ve la meta en su teléfono: la noticia hay que darla.
          secondary: AppButton.text(
            label: others.length == 1
                ? 'Contarle a ${others.single.name}'
                : 'Contarles',
            icon: AppIcons.share,
            expand: true,
            onPressed: () => unawaited(_tell(context, ref)),
          ),
        ),
      ),
    );
  }
}

/// Un escalón por persona, de quien más puso a quien menos. Quien completó la
/// meta va encima: su escalón es el que termina de subir.
class _Steps extends StatelessWidget {
  const _Steps(this.goal, this.frame);

  final SharedGoal goal;
  final SunriseFrame frame;

  List<int> get _amounts {
    final by = goal.byMember;
    final last = goal.contributions.first.personId;
    final rest = [
      for (final MapEntry(key: id, value: amount) in by.entries)
        if (id != last && amount > 0) amount,
    ]..sort((a, b) => b.compareTo(a));
    return [...rest, by[last] ?? 0];
  }

  List<Terrace> _terraces(List<Color> colors) {
    final amounts = _amounts;
    final total = amounts.fold<int>(0, (sum, v) => sum + v);
    final out = <Terrace>[];
    var from = 0.0;
    for (final (i, amount) in amounts.indexed) {
      if (from >= frame.level) break;
      final to = math.min(from + amount / total, frame.level);
      out.add(
        Terrace(
          reach: 1 - 0.62 * i / amounts.length,
          top: to,
          bottom: from,
          color: colors[i % colors.length],
        ),
      );
      from = to;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // El dibujo va reflejado: los escalones suben hacia la derecha, como en
    // las metas propias.
    return Transform.flip(
      flipX: true,
      child: CustomPaint(
        size: Size(double.infinity, frame.height),
        painter: LandscapePainter(
          LandscapeScene(
            terraces: _terraces(c.terraces),
            sun: c.sun,
            sunX: 1 - frame.sunX,
            sunLevel: frame.sunLevel,
            sunRadius: frame.sunRadius,
            headroom: frame.headroom,
          ),
        ),
      ),
    );
  }
}
