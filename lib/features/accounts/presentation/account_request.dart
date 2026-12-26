import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// Va con "Conectar un banco" o "Cuenta a mano" cuando quien las abre espera la
/// cuenta de vuelta: un gasto a medio escribir, un traslado, la lista de
/// bancos.
///
/// La pantalla se cierra con el id de la cuenta y quien la abrió sigue donde
/// iba. Sin esto, se abriría el detalle encima y lo escrito quedaría escondido
/// debajo.
///
/// ```dart
/// final id = await context.push<String>(
///   Routes.connectAccount,
///   extra: const AccountRequest(),
/// );
/// ```
@immutable
class AccountRequest {
  const AccountRequest({
    this.name,
    this.kind,
    this.ownership,
    this.quiet = true,
  });

  /// Lo que ya se sabe de ella, para no volver a escribirlo.
  final String? name;
  final AccountKind? kind;
  final Ownership? ownership;

  /// Vuelve a un formulario donde la cuenta sale elegida: no hace falta un
  /// aviso breve, que además taparía su teclado.
  final bool quiet;

  /// Lo que pidió quien abrió la pantalla de [context]; `null` si no espera
  /// nada de vuelta.
  static AccountRequest? of(BuildContext context) =>
      extraOf<AccountRequest>(context);
}

/// Lo que se le pasó a la ruta de [context], si es un [T].
T? extraOf<T extends Object>(BuildContext context) {
  if (ModalRoute.of(context)?.settings is! Page) return null;
  final extra = GoRouterState.of(context).extra;
  return extra is T ? extra : null;
}
