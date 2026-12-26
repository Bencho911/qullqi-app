import 'package:flutter/widgets.dart';

import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/presentation/account_request.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// Va con "Inversión a mano" cuando la abre la lista de bancos y fondos: lleva
/// lo que ya se sabe y espera de vuelta el id de la inversión. Si la persona se
/// arrepiente, vuelve a la lista con su búsqueda.
@immutable
class InvestmentRequest {
  const InvestmentRequest({this.place, this.kind, this.ownership});

  final String? place;
  final InvestmentKind? kind;
  final Ownership? ownership;

  /// Lo que pidió quien abrió la pantalla de [context], si pidió algo.
  static InvestmentRequest? of(BuildContext context) =>
      extraOf<InvestmentRequest>(context);
}
