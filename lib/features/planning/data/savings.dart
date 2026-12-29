import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart' show meId;

/// Lo que la persona ha separado para metas en la vista activa: las suyas y su
/// parte en las que tiene con otras personas.
///
/// Es la misma cifra en Metas y en la explicación del Inicio. Esa plata sigue
/// en las cuentas y dentro del disponible: si faltara una parte, alguien la
/// gastaría creyendo que está libre.
@immutable
class Savings {
  const Savings({
    required this.own,
    required this.shared,
    this.sharedFailed = false,
  });

  final int own;

  /// Lo suyo en metas con otras personas, sin lo que pusieron ellas. Es plata
  /// personal: en Negocio es 0.
  final int shared;

  /// No se pudieron cargar las compartidas: [total] no las cuenta y hay que
  /// decirlo.
  final bool sharedFailed;

  int get total => own + shared;
}

final savingsProvider = Provider<AsyncValue<Savings>>((ref) {
  final goals = ref.watch(goalsProvider);
  final shared = ref.watch(sharedGoalsProvider);
  final scope = ref.watch(scopeProvider);
  final personal = scope != Scope.business;
  // Se esperan, para que la cifra no cambie sola al llegar; pero si fallan no
  // se llevan por delante las metas propias.
  return combineAsync(
    [goals, if (personal && !shared.failed) shared],
    () => Savings(
      own: goals.requireValue
          .where((g) => g.ownership.visibleIn(scope))
          .fold(0, (sum, g) => sum + g.saved),
      shared: personal && shared.hasValue
          ? shared.requireValue.fold(
              0,
              (sum, g) => sum + (g.byMember[meId] ?? 0),
            )
          : 0,
      sharedFailed: personal && shared.failed,
    ),
  );
});
