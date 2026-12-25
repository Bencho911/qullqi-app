import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/privacy/data/forget_person.dart';

/// Qué se pierde y qué se conserva al cerrar la sesión. Se dice igual en el
/// perfil y en el bloqueo.
const String signOutMessage =
    'Borramos el PIN de este teléfono y dejan de llegarte avisos aquí. Tus '
    'cuentas, movimientos y metas siguen guardados: para volver a entrar '
    'necesitas tu correo y tu contraseña.';

/// Borra el PIN de este teléfono. Si no se deja (pasa al restaurar un teléfono)
/// se sigue igual: el próximo que se cree lo reemplaza.
Future<void> forgetPin(IdentityVerifier identity) async {
  try {
    await identity.clearPin();
  } on Object {
    // Quedarse trabado aquí sería peor.
  }
}

/// Cierra la sesión en este teléfono.
Future<void> endSession(
  IdentityVerifier identity,
  SessionNotifier session,
) async {
  await forgetPin(identity);
  await session.signOut();
}

/// Cerrar la sesión, preguntando antes.
Future<void> signOutFlow(BuildContext context, WidgetRef ref) async {
  final identity = ref.read(identityVerifierProvider);
  final session = ref.read(sessionProvider.notifier);
  final ok = await confirmDestructive(
    context,
    title: '¿Cerrar sesión?',
    message: signOutMessage,
    confirmLabel: 'Cerrar sesión',
    cancelLabel: 'Seguir en Inti',
  );
  if (ok) await endSession(identity, session);
}

/// Eliminar la cuenta de Inti: dice qué se borra y qué no, pide el PIN y, al
/// terminar, lo confirma en la bienvenida.
Future<void> deleteAccountFlow(BuildContext context, WidgetRef ref) async {
  final sure = await confirmDestructive(
    context,
    title: '¿Eliminar tu cuenta de Inti?',
    message:
        'Se borra todo lo que registraste: cuentas, movimientos, metas, '
        'facturas y grupos. Inti deja de tener permiso para ver tus bancos. '
        'No se puede deshacer. Tu plata y tus cuentas en los bancos siguen '
        'igual.',
    confirmLabel: 'Eliminar mi cuenta de Inti',
    cancelLabel: 'Conservar mi cuenta',
  );
  if (!sure || !context.mounted) return;
  final ok = await confirmIdentity(
    context,
    reason: 'Confirma que quieres eliminar tu cuenta de Inti.',
    pinOnly: true,
  );
  if (!ok || !context.mounted) return;

  // La pantalla se va al cerrar la sesión: el aviso sale desde la app.
  final app = Navigator.of(context, rootNavigator: true).context;
  final container = ProviderScope.containerOf(context, listen: false);
  final identity = ref.read(identityVerifierProvider);
  final session = ref.read(sessionProvider.notifier);
  final auth = ref.read(authRepositoryProvider);
  final deleted = await runOrExplain(
    context,
    auth.deleteAccount,
    failed: 'No pudimos eliminar tu cuenta. Sigue como estaba.',
  );
  if (!deleted) return;
  await endSession(identity, session);
  await forgetPerson(container);
  if (app.mounted) showToast(app, 'Eliminamos tu cuenta de Inti');
}
