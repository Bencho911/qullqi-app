import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/security/pin_guard.dart';
import 'package:inti/core/session/forget_person.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Qué se pierde y qué se conserva al cerrar la sesión. Se dice igual en el
/// perfil y en el bloqueo.
const String signOutMessage =
    'Borramos el PIN de este teléfono y dejan de llegarte avisos aquí. Tus '
    'cuentas, movimientos y metas siguen guardados: para volver a entrar '
    'necesitas tu correo y tu contraseña. Si entra otra persona, no ve nada '
    'tuyo.';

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
    vibrates: true,
  );
  if (ok) await endSession(identity, session);
}

/// Eliminar la cuenta de Inti: dice qué se borra y qué no, y pide el PIN.
/// `true` si la persona está segura.
Future<bool> confirmDeletion(BuildContext context) async {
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
  if (!sure || !context.mounted) return false;
  return await confirmIdentity(
    context,
    reason: 'Confirma que quieres eliminar tu cuenta de Inti.',
    pinOnly: true,
  );
}

/// La cuenta ya no existe: en este teléfono tampoco queda nada, y se dice en la
/// bienvenida. [app] es un contexto que sigue vivo (ver [lastingContext]): la
/// pantalla que lo pidió se va al cerrar la sesión, o ya se fue.
Future<void> leaveNothing(BuildContext app, ProviderContainer container) async {
  await endSession(
    container.read(identityVerifierProvider),
    container.read(sessionProvider.notifier),
  );
  await forgetPerson(container);
  if (app.mounted) showToast(app, 'Eliminamos tu cuenta de Inti');
}
